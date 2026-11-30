import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/voice_intent.dart';
import '../services/audio_notification_service.dart';
import '../services/cloud_voice_service.dart';
import '../services/intent_service.dart';
import '../services/permission_service.dart';
import '../services/tts_service.dart';
import '../services/voice_service.dart';

export '../services/audio_notification_service.dart' show VoiceNotification;

enum VoiceState { idle, listening, processing, error }

enum VoiceFeedback {
  stopRecognition,
  micPermission,
  recognitionFailed,
  recognitionUnavailable,
  speechLocaleUnavailable,
  startRecognition,
  ttsUnavailable,
  cloudFallback,
}

class VoiceProvider extends ChangeNotifier {
  VoiceProvider({
    VoiceService? voice,
    TtsService? tts,
    this.permissions = const PermissionService(),
    this.cloud,
    this.intents,
    this.savedCloudConsent,
    this._notifications,
  }) : voice = voice ?? DeviceVoiceService(),
       tts = tts ?? DeviceTtsService();

  final VoiceService voice;
  final TtsService tts;
  final PermissionService permissions;
  final CloudVoiceService? cloud;
  final IntentService? intents;
  final bool Function()? savedCloudConsent;

  /// Centralised audio notification service. Created lazily if not injected.
  AudioNotificationService get notifications =>
      _notifications ??= AudioNotificationService();
  AudioNotificationService? _notifications;

  VoiceState state = VoiceState.idle;
  VoiceFeedback? feedback;
  bool needsSettings = false;
  bool get cloudEnabled =>
      cloud?.token() != null && savedCloudConsent?.call() == true;

  Future<void> signalSent() =>
      _ignore(() => notifications.play(VoiceNotification.submitted));

  String transcript = '';
  bool _disposed = false;
  bool _cloudRecording = false;
  bool _deviceNext = false;
  // After a cloud failure (no consent, no server keys, no network) use the phone's own
  // recogniser for a while instead of failing again on every try.
  DateTime? _cloudDownUntil;
  String _language = 'en-IN';
  bool get _cloudDown =>
      _cloudDownUntil != null && DateTime.now().isBefore(_cloudDownUntil!);
  int _session = 0;
  int _deviceSession = 0;
  int _playback = 0;
  Timer? _limit;
  ({String text, String language})? _lastSpeech, _instruction;
  Uint8List? _lastAudio;
  String? _instructionOwner;
  String? _cloudSpeechOwner;

  bool get canReplay => _lastSpeech != null;

  void update(VoiceState value, [VoiceFeedback? reason]) {
    if (_disposed) return;
    final wasError = state == VoiceState.error;
    state = value;
    feedback = reason;
    // Fire audible notifications on state transitions.
    if (value == VoiceState.listening && !wasError) {
      _notifications?.recordingActive = true;
      _ignoreAsync(() => notifications.play(VoiceNotification.micStart));
    } else if (value == VoiceState.error) {
      _notifications?.recordingActive = false;
      _ignoreAsync(() => notifications.play(VoiceNotification.error));
    } else if (value == VoiceState.idle || value == VoiceState.processing) {
      _notifications?.recordingActive = false;
    }
    notifyListeners();
  }

  void enterText(String text) {
    transcript = text.trim();
    update(VoiceState.idle);
  }

  Future<VoiceIntent> interpret(String language) {
    final service = intents;
    if (service == null) throw StateError('Intent service unavailable');
    return service.interpret(transcript, language);
  }

  Future<void> toggle(String language) async {
    if (state == VoiceState.processing) return;
    if (state == VoiceState.listening) {
      await _finish();
      return;
    }
    _language = language;
    final session = ++_session;
    needsSettings = false;
    transcript = '';
    update(VoiceState.processing);
    unawaited(stopSpeaking());
    if (session != _session) return;

    final tryCloud = cloudEnabled && !_deviceNext && !_cloudDown;
    _deviceNext = false;
    if (tryCloud && cloud != null) {
      try {
        _cloudRecording = true;
        final ready = await cloud!.begin();
        if (session != _session) return;
        if (ready) {
          _limit = Timer(
            const Duration(seconds: 24),
            () => unawaited(_finish()),
          );
          update(VoiceState.listening);
          final paused = cloud!.speechPaused;
          if (paused != null) {
            unawaited(
              paused.then((_) async {
                if (session == _session) await _finish();
              }),
            );
          }
          final ended = cloud!.recordingEnded;
          if (ended != null) {
            unawaited(
              ended.then((_) async {
                if (session == _session) await _finish();
              }),
            );
          }
          return;
        }
        _cloudRecording = false;
        update(VoiceState.error, VoiceFeedback.micPermission);
        return;
      } catch (_) {
        if (session != _session) return;
        _cloudRecording = false;
        await _ignore(cloud!.cancelRecording);
        if (session != _session) return;
      }
    }

    _deviceSession = session;
    try {
      if (!kIsWeb) {
        final permission = await permissions.requestMicrophone();
        if (session != _session) return;
        if (!permission.isGranted) {
          needsSettings = permission.isPermanentlyDenied;
          update(VoiceState.error, VoiceFeedback.micPermission);
          return;
        }
      }
      final available = await voice.initialise(
        onError: (_) {
          if (_deviceSession == _session && !_cloudRecording) {
            update(VoiceState.error, VoiceFeedback.recognitionFailed);
          }
        },
        onStatus: (status) {
          if (_deviceSession == _session &&
              !_cloudRecording &&
              status == 'done' &&
              state == VoiceState.listening) {
            update(VoiceState.idle);
          }
        },
      );
      if (session != _session) return;
      if (!available) {
        update(VoiceState.error, VoiceFeedback.recognitionUnavailable);
        return;
      }
      await voice.startListening(language, (text) {
        if (session != _session || _disposed) return;
        transcript = text;
        notifyListeners();
      });
      if (session == _session && state == VoiceState.processing) {
        update(VoiceState.listening);
      }
    } on UnsupportedError {
      if (session == _session) {
        update(VoiceState.error, VoiceFeedback.speechLocaleUnavailable);
      }
    } catch (_) {
      if (session == _session) {
        update(VoiceState.error, VoiceFeedback.startRecognition);
      }
    }
  }

  Future<void> _finish() async {
    if (state != VoiceState.listening) return;
    final session = _session;
    final cloudRecording = _cloudRecording;
    _limit?.cancel();
    update(VoiceState.processing);
    try {
      if (cloudRecording) {
        if (!cloudEnabled) {
          await stop();
          return;
        }
        final result = await cloud!.finish();
        if (session != _session) return;
        transcript = result;
        _cloudRecording = false;
        update(
          result.isEmpty ? VoiceState.error : VoiceState.idle,
          result.isEmpty ? VoiceFeedback.recognitionFailed : null,
        );
      } else {
        await voice.stopListening();
        if (session == _session && state == VoiceState.processing) {
          update(VoiceState.idle);
        }
      }
    } catch (_) {
      if (session != _session) return;
      _cloudRecording = false;
      if (cloudRecording) {
        _cloudDownUntil = DateTime.now().add(const Duration(minutes: 5));
        _deviceNext = true;
        update(VoiceState.error, VoiceFeedback.cloudFallback);
      } else {
        update(VoiceState.error, VoiceFeedback.stopRecognition);
      }
    }
  }

  Future<bool> speak(
    String text,
    String language, {
    bool instruction = false,
  }) async {
    if (state == VoiceState.listening || state == VoiceState.processing) {
      return false;
    }
    final speech = (text: text, language: language);
    if (instruction) {
      _instruction = speech;
      _instructionOwner = cloud?.token();
    }
    if (_lastSpeech != speech) _lastAudio = null;
    _lastSpeech = speech;
    if (!_disposed) notifyListeners();
    return _play(speech);
  }

  Future<bool> _play(({String text, String language}) speech) async {
    final playback = ++_playback;
    final owner = cloud?.token();
    await _stopOutput();
    if (playback != _playback || _disposed) return true;

    // Signal that a response is ready to play. Non-blocking: does not delay TTS.
    _notifications?.playbackActive = false;
    _ignoreAsync(() => notifications.play(VoiceNotification.responseReady));
    if (playback != _playback || _disposed) return true;

    _notifications?.playbackActive = true;
    try {
      try {
        await tts.speak(speech.text, speech.language);
        if (playback == _playback) {
          _notifications?.playbackActive = false;
          _ignoreAsync(
            () => notifications.play(VoiceNotification.speakComplete),
          );
        }
        return true;
      } catch (_) {
        if (playback != _playback || _disposed) return true;
      }
      if (cloudEnabled && cloud != null && owner == cloud?.token()) {
        try {
          final cached = _cloudSpeechOwner == owner ? _lastAudio : null;
          final audio =
              cached ?? await cloud!.synthesize(speech.text, speech.language);
          if (playback != _playback ||
              _disposed ||
              owner != cloud?.token() ||
              !cloudEnabled) {
            return true;
          }
          await cloud!.play(audio);
          if (playback == _playback &&
              cloudEnabled &&
              owner == cloud?.token()) {
            _lastAudio = audio;
            _cloudSpeechOwner = owner;
            _notifications?.playbackActive = false;
            _ignoreAsync(
              () => notifications.play(VoiceNotification.speakComplete),
            );
          }
          return true;
        } catch (_) {
          if (playback != _playback || _disposed) return true;
        }
      }
    } finally {
      if (playback == _playback) _notifications?.playbackActive = false;
    }
    update(VoiceState.error, VoiceFeedback.ttsUnavailable);
    return false;
  }

  Future<void> replay() async {
    final speech = _lastSpeech;
    if (speech != null) await _play(speech);
  }

  Future<bool> repeatInstruction() async {
    final instruction = _instruction;
    if (instruction == null || _instructionOwner != cloud?.token()) {
      return false;
    }
    await speak(instruction.text, instruction.language, instruction: true);
    return true;
  }

  Future<void> stopSpeaking() async {
    ++_playback;
    _notifications?.playbackActive = false;
    await _stopOutput();
  }

  Future<void> _stopOutput() async {
    await Future.wait([
      _ignore(tts.stopSpeaking),
      if (cloud != null) _ignore(cloud!.stopPlayback),
    ]);
  }

  Future<void> stop() async {
    ++_session;
    _limit?.cancel();
    transcript = '';
    _cloudRecording = false;
    _deviceNext = false;
    _lastAudio = null;
    _lastSpeech = null;
    _notifications?.recordingActive = false;
    _notifications?.playbackActive = false;
    update(VoiceState.idle);
    await Future.wait([
      _ignore(voice.cancelListening),
      if (cloud != null) _ignore(cloud!.cancelRecording),
      stopSpeaking(),
    ]);
  }

  Future<void> _ignore(Future<void> Function() action) async {
    try {
      await action();
    } catch (_) {
      // Plugins may be absent or the recording may already have ended.
    }
  }

  void _ignoreAsync(Future<void> Function() action) {
    unawaited(_ignore(action));
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(
      stop().then((_) async {
        if (_notifications != null) await _ignore(_notifications!.dispose);
        if (cloud != null) await _ignore(cloud!.dispose);
      }),
    );
    super.dispose();
  }
}

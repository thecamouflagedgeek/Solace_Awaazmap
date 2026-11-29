import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/voice_intent.dart';
import '../services/cloud_voice_service.dart';
import '../services/intent_service.dart';
import '../services/permission_service.dart';
import '../services/tts_service.dart';
import '../services/voice_service.dart';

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
  }) : voice = voice ?? DeviceVoiceService(),
       tts = tts ?? DeviceTtsService();

  final VoiceService voice;
  final TtsService tts;
  final PermissionService permissions;
  final CloudVoiceService? cloud;
  final IntentService? intents;
  VoiceState state = VoiceState.idle;
  VoiceFeedback? feedback;
  bool needsSettings = false;
  String? _consentToken;
  bool get cloudEnabled =>
      _consentToken != null && _consentToken == cloud?.token();
  String transcript = '';
  bool _disposed = false;
  bool _cloudRecording = false;
  bool _deviceNext = false;
  int _session = 0;
  int _deviceSession = 0;
  int _playback = 0;
  Timer? _limit;
  ({String text, String language})? _lastSpeech, _instruction;
  Uint8List? _lastAudio;
  String? _instructionOwner;
  String? _cloudSpeechOwner;
  bool _lastCloudOnly = false;

  bool get canReplay => _lastSpeech != null;

  void update(VoiceState value, [VoiceFeedback? reason]) {
    if (_disposed) return;
    state = value;
    feedback = reason;
    notifyListeners();
  }

  bool authorizeCloud() {
    _consentToken = cloud?.token();
    _deviceNext = false;
    notifyListeners();
    return cloudEnabled;
  }

  void useCloud(bool value) {
    _consentToken = value ? cloud?.token() : null;
    if (!cloudEnabled) _lastAudio = null;
    unawaited(stop());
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
    final session = ++_session;
    needsSettings = false;
    transcript = '';
    update(VoiceState.processing);
    await stopSpeaking();
    if (session != _session) return;

    final tryCloud = cloudEnabled && !_deviceNext;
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
          return;
        }
        _cloudRecording = false;
        update(VoiceState.error, VoiceFeedback.micPermission);
        return;
      } catch (_) {
        if (session != _session) return;
        _deviceNext = true;
        _cloudRecording = false;
        await _ignore(cloud!.cancelRecording);
        if (session == _session) {
          update(VoiceState.error, VoiceFeedback.cloudFallback);
        }
        return;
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
        _deviceNext = true;
        update(VoiceState.error, VoiceFeedback.cloudFallback);
      } else {
        update(VoiceState.error, VoiceFeedback.stopRecognition);
      }
    }
  }

  Future<void> speak(
    String text,
    String language, {
    bool instruction = false,
  }) async {
    if (state == VoiceState.listening || state == VoiceState.processing) return;
    final speech = (text: text, language: language);
    if (instruction) {
      _instruction = speech;
      _instructionOwner = cloud?.token();
    }
    _lastSpeech = speech;
    _lastCloudOnly = false;
    _lastAudio = null;
    if (!_disposed) notifyListeners();
    await _play(speech);
  }

  Future<bool> speakCloud(String text, String language) async {
    if (!cloudEnabled ||
        state == VoiceState.listening ||
        state == VoiceState.processing) {
      return false;
    }
    final speech = (text: text, language: language);
    final owner = cloud?.token();
    final cached = _lastSpeech == speech && _cloudSpeechOwner == owner
        ? _lastAudio
        : null;
    _lastSpeech = speech;
    _lastCloudOnly = true;
    _lastAudio = null;
    if (!_disposed) notifyListeners();
    return _play(speech, cached: cached, cloudOnly: true);
  }

  Future<bool> _play(
    ({String text, String language}) speech, {
    Uint8List? cached,
    bool cloudOnly = false,
  }) async {
    final playback = ++_playback;
    final owner = cloud?.token();
    await _stopOutput();
    if (playback != _playback || _disposed) return true;
    if (cloudEnabled && cloud != null && owner == cloud?.token()) {
      try {
        final audio =
            cached ?? await cloud!.synthesize(speech.text, speech.language);
        if (playback != _playback || _disposed || owner != cloud?.token()) {
          return true;
        }
        _lastAudio = audio;
        _cloudSpeechOwner = owner;
        await cloud!.play(audio);
        return true;
      } catch (_) {
        if (playback != _playback || _disposed) return true;
      }
    }
    if (cloudOnly) return false;
    try {
      if (!_disposed && playback == _playback) {
        await tts.speak(speech.text, speech.language);
      }
    } catch (_) {
      if (playback == _playback) {
        update(VoiceState.error, VoiceFeedback.ttsUnavailable);
      }
      return false;
    }
    return true;
  }

  Future<void> replay() async {
    final speech = _lastSpeech;
    if (speech == null) return;
    if (_lastCloudOnly) {
      await speakCloud(speech.text, speech.language);
    } else {
      await _play(
        speech,
        cached: _cloudSpeechOwner == cloud?.token() ? _lastAudio : null,
      );
    }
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
    _lastAudio = null;
    _lastSpeech = null;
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

  @override
  void dispose() {
    _disposed = true;
    unawaited(
      stop().then((_) async {
        if (cloud != null) await _ignore(cloud!.dispose);
      }),
    );
    super.dispose();
  }
}

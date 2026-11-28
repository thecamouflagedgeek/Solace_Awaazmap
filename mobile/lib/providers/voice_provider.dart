import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/permission_service.dart';
import '../services/tts_service.dart';
import '../services/voice_service.dart';

enum VoiceState { idle, listening, processing, error }

class VoiceProvider extends ChangeNotifier {
  VoiceProvider({
    VoiceService? voice,
    TtsService? tts,
    this.permissions = const PermissionService(),
  }) : voice = voice ?? DeviceVoiceService(),
       tts = tts ?? DeviceTtsService();

  final VoiceService voice;
  final TtsService tts;
  final PermissionService permissions;
  VoiceState state = VoiceState.idle;
  bool needsSettings = false;
  String transcript = '';
  String? message;
  bool _disposed = false;
  int _session = 0;

  void update(VoiceState value, [String? feedback]) {
    if (_disposed) return;
    state = value;
    message = feedback;
    notifyListeners();
  }

  Future<void> toggle(String language) async {
    if (state == VoiceState.listening) {
      update(VoiceState.processing);
      try {
        await voice.stopListening();
        if (state == VoiceState.processing) update(VoiceState.idle);
      } catch (_) {
        update(VoiceState.error, 'Could not stop recognition.');
      }
      return;
    }

    final session = ++_session;
    needsSettings = false;
    transcript = '';
    update(VoiceState.processing);
    try {
      await tts.stopSpeaking();
      final permission = await permissions.requestMicrophone();
      if (session != _session) return;
      if (!permission.isGranted) {
        needsSettings = permission.isPermanentlyDenied;
        update(
          VoiceState.error,
          'Microphone access is required for the speech test.',
        );
        return;
      }
      final available = await voice.initialise(
        onError: (_) =>
            update(VoiceState.error, 'Device speech recognition failed.'),
        onStatus: (status) {
          if (status == 'done' && state != VoiceState.error) {
            update(VoiceState.idle);
          }
        },
      );
      if (session != _session) return;
      if (!available) {
        update(VoiceState.error, 'Device speech recognition is unavailable.');
        return;
      }
      await voice.startListening(language, (text) {
        if (session != _session || _disposed) return;
        transcript = text;
        notifyListeners();
      });
      if (session != _session) {
        await voice.cancelListening();
      } else if (state == VoiceState.processing) {
        update(VoiceState.listening);
      }
    } on UnsupportedError {
      update(
        VoiceState.error,
        'The selected speech language is unavailable on this device.',
      );
    } catch (_) {
      update(VoiceState.error, 'Could not start the device speech test.');
    }
  }

  Future<void> speak(String text, String language) async {
    try {
      await tts.speak(text, language);
    } catch (_) {
      update(
        VoiceState.error,
        'Spoken feedback is unavailable for this language.',
      );
    }
  }

  Future<void> stop() async {
    ++_session;
    update(VoiceState.idle);
    try {
      await voice.cancelListening();
      await tts.stopSpeaking();
    } catch (_) {
      // Platform plugins may be absent when running tests.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    super.dispose();
  }
}

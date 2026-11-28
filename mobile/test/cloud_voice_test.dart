import 'dart:typed_data';

import 'package:awaazmap/providers/voice_provider.dart';
import 'package:awaazmap/services/cloud_voice_service.dart';
import 'package:awaazmap/services/permission_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:awaazmap/services/tts_service.dart';
import 'package:flutter_test/flutter_test.dart';

class _Cloud extends CloudVoiceService {
  _Cloud(super.token);
  int recordings = 0, plays = 0, syntheses = 0;
  bool failTranscription = false;

  @override
  Future<bool> begin() async {
    recordings++;
    return true;
  }

  @override
  Future<String> finish() async {
    if (failTranscription) throw StateError('Provider request failed');
    return 'मला hospital शोधायचे आहे';
  }

  @override
  Future<Uint8List> synthesize(String text, String language) async {
    expect(language, 'mr-IN');
    syntheses++;
    return Uint8List(44);
  }

  @override
  Future<void> play(Uint8List wav) async {
    plays++;
  }

  @override
  Future<void> cancelRecording() async {}

  @override
  Future<void> stopPlayback() async {}

  @override
  Future<void> dispose() async {}
}

class _DeviceTts implements TtsService {
  int calls = 0;

  @override
  Future<bool> isAvailable(String language) async => true;

  @override
  Future<void> speak(String text, String language) async {
    calls++;
  }

  @override
  Future<void> stopSpeaking() async {}
}

class _Permissions extends PermissionService {
  int prompts = 0;

  @override
  Future<PermissionStatus> requestMicrophone() async {
    prompts++;
    return PermissionStatus.denied;
  }
}

void main() {
  test(
    'cloud voice requires current account consent and supports replay',
    () async {
      var token = 'test-account';
      final cloud = _Cloud(() => token);
      final device = _DeviceTts();
      final voice = VoiceProvider(cloud: cloud, tts: device);
      addTearDown(voice.dispose);

      await voice.speak('उदाहरण', 'mr-IN');
      expect(device.calls, 1);
      expect(cloud.syntheses, 0);

      voice.useCloud(true);
      await voice.toggle('mr-IN');
      expect(voice.state, VoiceState.listening);
      await voice.toggle('mr-IN');
      expect(voice.transcript, 'मला hospital शोधायचे आहे');
      await voice.speak('उदाहरण', 'mr-IN');
      await voice.replay();
      expect(cloud.recordings, 1);
      expect(cloud.syntheses, 1);
      expect(cloud.plays, 2);

      token = 'other-account';
      expect(voice.cloudEnabled, isFalse);
      await voice.speak('उदाहरण', 'mr-IN');
      expect(cloud.syntheses, 1);
      expect(device.calls, 2);
    },
  );

  test(
    'cloud failure requires a fresh tap and leaves typed input available',
    () async {
      final cloud = _Cloud(() => 'test-account')..failTranscription = true;
      final permission = _Permissions();
      final voice = VoiceProvider(
        cloud: cloud,
        tts: _DeviceTts(),
        permissions: permission,
      );
      addTearDown(voice.dispose);
      voice.useCloud(true);
      await voice.toggle('mr-IN');
      await voice.toggle('mr-IN');
      expect(voice.cloudEnabled, isTrue);
      expect(voice.feedback, VoiceFeedback.cloudFallback);
      expect(permission.prompts, 0);
      await voice.toggle('mr-IN');
      expect(permission.prompts, 1);
      expect(cloud.recordings, 1);
      voice.enterText('Show my Medical ID');
      expect(voice.state, VoiceState.idle);
      expect(voice.transcript, 'Show my Medical ID');
    },
  );
}

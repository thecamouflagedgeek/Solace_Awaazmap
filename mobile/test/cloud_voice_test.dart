import 'dart:async';

import 'package:awaazmap/providers/voice_provider.dart';
import 'package:awaazmap/services/cloud_voice_service.dart';
import 'package:awaazmap/services/permission_service.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:awaazmap/services/tts_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';

class _Cloud extends CloudVoiceService {
  _Cloud(super.token);
  int recordings = 0, plays = 0, syntheses = 0, finishes = 0;
  bool failTranscription = false;
  final ended = Completer<void>();

  @override
  Future<void> get recordingEnded => ended.future;

  @override
  Future<bool> begin() async {
    recordings++;
    return true;
  }

  @override
  Future<String> finish() async {
    finishes++;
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
  bool unavailable = false;
  Future<void>? pendingStop;

  @override
  Future<bool> isAvailable(String language) async => true;

  @override
  Future<void> speak(String text, String language) async {
    calls++;
    if (unavailable) throw StateError('Device voice unavailable');
  }

  @override
  Future<void> stopSpeaking() async => await pendingStop;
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
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'recording starts during audio teardown and submits when the stream closes',
    () async {
      final cloud = _Cloud(() => 'test-account');
      final teardown = Completer<void>();
      final voice = VoiceProvider(
        cloud: cloud,
        tts: _DeviceTts()..pendingStop = teardown.future,
        savedCloudConsent: () => true,
      );
      addTearDown(voice.dispose);
      addTearDown(() {
        if (!teardown.isCompleted) teardown.complete();
      });

      await voice.toggle('mr-IN');
      expect(voice.state, VoiceState.listening);
      expect(cloud.finishes, 0);
      cloud.ended.complete();
      await Future<void>.delayed(Duration.zero);
      expect(voice.transcript, 'मला hospital शोधायचे आहे');
      expect(voice.state, VoiceState.idle);
      expect(cloud.finishes, 1);
    },
  );

  test(
    'Flutter TTS uses a compatible locale and detects start errors',
    () async {
      const channel = MethodChannel('flutter_tts');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const codec = StandardMethodCodec();
      var fail = false;
      final locales = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'isLanguageAvailable':
            return call.arguments == 'en';
          case 'setLanguage':
            locales.add(call.arguments as String);
            return 1;
          case 'speak':
            await messenger.handlePlatformMessage(
              channel.name,
              codec.encodeMethodCall(
                MethodCall(
                  fail ? 'speak.onError' : 'speak.onStart',
                  fail ? 'not-allowed' : null,
                ),
              ),
              (_) {},
            );
            return 1;
          default:
            return 1;
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final tts = DeviceTtsService();
      await tts.speak('Walk ahead', 'en-IN');
      expect(locales, ['en']);
      fail = true;
      await expectLater(tts.speak('Walk ahead', 'en-IN'), throwsStateError);
    },
  );

  test(
    'cloud voice requires current account consent and supports replay',
    () async {
      var token = 'test-account';
      String? consentOwner;
      final cloud = _Cloud(() => token);
      final device = _DeviceTts();
      final voice = VoiceProvider(
        cloud: cloud,
        tts: device,
        savedCloudConsent: () => consentOwner == token,
      );
      addTearDown(voice.dispose);

      await voice.speak('उदाहरण', 'mr-IN');
      expect(device.calls, 1);
      expect(cloud.syntheses, 0);

      consentOwner = token;
      await voice.toggle('mr-IN');
      expect(voice.state, VoiceState.listening);
      await voice.toggle('mr-IN');
      expect(voice.transcript, 'मला hospital शोधायचे आहे');
      await voice.speak('उदाहरण', 'mr-IN');
      await voice.replay();
      expect(device.calls, 3);
      expect(cloud.syntheses, 0);

      device.unavailable = true;
      expect(await voice.speak('उदाहरण', 'mr-IN'), isTrue);
      await voice.replay();
      expect(cloud.recordings, 1);
      expect(cloud.syntheses, 1);
      expect(cloud.plays, 2);

      token = 'other-account';
      expect(voice.cloudEnabled, isFalse);
      expect(await voice.speak('उदाहरण', 'mr-IN'), isFalse);
      expect(cloud.syntheses, 1);
      expect(device.calls, 6);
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
        savedCloudConsent: () => true,
      );
      addTearDown(voice.dispose);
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

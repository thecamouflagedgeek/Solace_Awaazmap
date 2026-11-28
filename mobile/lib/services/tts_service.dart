import 'package:flutter_tts/flutter_tts.dart';

abstract interface class TtsService {
  Future<bool> isAvailable(String language);
  Future<void> speak(String text, String language);
  Future<void> stopSpeaking();
}

class DeviceTtsService implements TtsService {
  final _tts = FlutterTts();

  @override
  Future<bool> isAvailable(String language) async =>
      await _tts.isLanguageAvailable(language) == true;

  @override
  Future<void> speak(String text, String language) async {
    if (!await isAvailable(language)) {
      throw UnsupportedError('TTS locale unavailable');
    }
    await _tts.setLanguage(language);
    await _tts.speak(text);
  }

  @override
  Future<void> stopSpeaking() async {
    await _tts.stop();
  }
}

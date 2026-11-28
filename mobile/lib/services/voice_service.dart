import 'package:speech_to_text/speech_to_text.dart';

abstract interface class VoiceService {
  Future<bool> initialise({
    required void Function(String) onStatus,
    required void Function(String) onError,
  });
  Future<void> startListening(String language, void Function(String) onText);
  Future<void> stopListening();
  Future<void> cancelListening();
  bool isAvailable();
  Future<List<String>> getSupportedLanguages();
}

class DeviceVoiceService implements VoiceService {
  final _speech = SpeechToText();

  @override
  Future<bool> initialise({
    required void Function(String) onStatus,
    required void Function(String) onError,
  }) => _speech.initialize(
    onStatus: onStatus,
    onError: (error) => onError(error.errorMsg),
  );

  @override
  bool isAvailable() => _speech.isAvailable;

  @override
  Future<List<String>> getSupportedLanguages() async =>
      (await _speech.locales()).map((locale) => locale.localeId).toList();

  @override
  Future<void> startListening(
    String language,
    void Function(String) onText,
  ) async {
    final locales = await getSupportedLanguages();
    String normalized(String locale) =>
        locale.replaceAll('_', '-').toLowerCase();
    final requested = normalized(language);
    final primary = requested.split('-').first;
    final deviceLocale =
        locales.where((item) => normalized(item) == requested).firstOrNull ??
        locales
            .where((item) => normalized(item).split('-').first == primary)
            .firstOrNull;
    if (deviceLocale == null) {
      throw UnsupportedError('Speech locale unavailable');
    }
    await _speech.listen(
      onResult: (result) => onText(result.recognizedWords),
      listenOptions: SpeechListenOptions(
        cancelOnError: true,
        localeId: deviceLocale,
        listenFor: const Duration(seconds: 15),
      ),
    );
  }

  @override
  Future<void> stopListening() => _speech.stop();

  @override
  Future<void> cancelListening() => _speech.cancel();
}

import 'dart:async';

import 'package:flutter_tts/flutter_tts.dart';

abstract interface class TtsService {
  Future<bool> isAvailable(String language);
  Future<void> speak(String text, String language);
  Future<void> stopSpeaking();
}

class DeviceTtsService implements TtsService {
  static const _platformTimeout = Duration(seconds: 5);
  final _tts = FlutterTts();
  Completer<bool>? _starting;
  int _generation = 0;
  bool _speechIssued = false;

  DeviceTtsService() {
    _tts.setStartHandler(() => _ready(true));
    _tts.setErrorHandler((_) => _ready(false));
  }

  void _ready(bool started) {
    final pending = _starting;
    if (pending != null && !pending.isCompleted) pending.complete(started);
  }

  @override
  Future<bool> isAvailable(String language) async =>
      await _tts.isLanguageAvailable(language).timeout(_platformTimeout) == true;

  @override
  Future<void> speak(String text, String language) async {
    final generation = ++_generation;
    final base = language.split('-').first;
    final locale = await isAvailable(language)
        ? language
        : base != language && await isAvailable(base)
        ? base
        : null;
    if (generation != _generation) return;
    if (locale == null) {
      throw UnsupportedError('TTS locale unavailable');
    }
    await _tts.setLanguage(locale).timeout(_platformTimeout);
    if (generation != _generation) return;
    final starting = _starting = Completer<bool>();
    _speechIssued = true;
    try {
      final result = await _tts.speak(text).timeout(_platformTimeout);
      if (result == 0 ||
          !await starting.future.timeout(
            const Duration(seconds: 4),
            onTimeout: () => false,
          )) {
        if (generation != _generation) return;
        await _stopEngine();
        throw StateError('Device speech did not start');
      }
    } finally {
      if (identical(_starting, starting)) _starting = null;
    }
  }

  @override
  Future<void> stopSpeaking() async {
    ++_generation;
    _ready(false);
    await _stopEngine();
  }

  Future<void> _stopEngine() async {
    if (!_speechIssued) return;
    _speechIssued = false;
    await _tts.stop().timeout(_platformTimeout);
  }
}

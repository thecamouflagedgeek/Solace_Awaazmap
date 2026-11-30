import 'dart:async';

import 'package:flutter/foundation.dart';

import '../services/sos_siren.dart';

class EmergencyProvider extends ChangeNotifier {
  EmergencyProvider(this.siren);
  final SosSiren siren;
  bool sirenActive = false;
  bool sirenFailed = false;
  bool _disposed = false;
  int _playback = 0;
  StreamSubscription<void>? _completion;

  @override
  void dispose() {
    _disposed = true;
    ++_playback;
    unawaited(_releaseSiren());
    super.dispose();
  }

  Future<void> _releaseSiren() async {
    try {
      await Future.wait([
        siren.dispose(),
        if (_completion != null) _completion!.cancel(),
      ]);
    } catch (_) {
      // Audio plugins may already have been detached from the app.
    }
  }

  Future<void> playSiren() async {
    if (sirenActive || _disposed) return;
    final playback = ++_playback;
    sirenActive = true;
    sirenFailed = false;
    notifyListeners();
    try {
      _completion ??= siren.completed.listen((_) {
        if (_disposed || !sirenActive) return;
        sirenActive = false;
        notifyListeners();
      });
      await siren.play();
    } catch (_) {
      if (_disposed || playback != _playback) return;
      sirenActive = false;
      sirenFailed = true;
      notifyListeners();
    }
  }

  Future<void> stopSiren() async {
    ++_playback;
    if (!sirenActive) return;
    sirenActive = false;
    if (!_disposed) notifyListeners();
    try {
      await siren.stop();
    } catch (_) {
      if (_disposed) return;
      sirenFailed = true;
      notifyListeners();
    }
  }
}

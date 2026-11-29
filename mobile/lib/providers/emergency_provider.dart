import 'dart:async';

import 'package:flutter/foundation.dart';

import '../models/emergency_model.dart';
import '../services/emergency_service.dart';
import '../services/sos_siren.dart';

class EmergencyProvider extends ChangeNotifier {
  EmergencyProvider(this.service, this.siren);
  final EmergencyService service;
  final SosSiren siren;
  EmergencyIncident? incident;
  bool busy = false;
  bool failed = false;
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

  Future<void> simulate() async {
    if (busy || sirenActive || _disposed) return;
    final playback = _playback;
    busy = true;
    failed = false;
    sirenFailed = false;
    incident = null;
    notifyListeners();
    try {
      final result = await service.triggerSOS();
      if (_disposed) return;
      incident = result;
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
    if (playback == _playback) await playSiren();
  }

  Future<void> playSiren() async {
    if (incident == null || sirenActive || _disposed) return;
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

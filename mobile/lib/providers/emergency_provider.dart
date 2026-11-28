import 'package:flutter/foundation.dart';

import '../models/emergency_model.dart';
import '../services/emergency_service.dart';

class EmergencyProvider extends ChangeNotifier {
  EmergencyProvider(this.service);
  final EmergencyService service;
  EmergencyIncident? incident;
  bool busy = false;
  bool failed = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  Future<void> simulate() async {
    if (busy) return;
    busy = true;
    failed = false;
    incident = null;
    notifyListeners();
    try {
      incident = await service.triggerSOS();
    } catch (_) {
      failed = true;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }
}

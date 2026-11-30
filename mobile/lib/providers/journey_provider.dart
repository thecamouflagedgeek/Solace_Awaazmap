import 'package:flutter/foundation.dart';

import '../config/api_config.dart';
import '../models/journey_model.dart';
import '../services/journey_service.dart';
import '../utils/coordinate_utils.dart';

class JourneyProvider extends ChangeNotifier {
  JourneyProvider(this.service);
  final JourneyService service;
  Journey? value;
  String? _token;
  DateTime? _lastUpdate;
  bool _updating = false;
  bool _ending = false;
  bool _starting = false;
  int _generation = 0;
  bool get isActive => value?.shareExpiresAt?.isAfter(DateTime.now()) == true;

  Future<void> restore() async {
    if (value != null || _starting) return;
    final generation = _generation;
    final active = await service.active();
    if (active == null ||
        generation != _generation ||
        value != null ||
        _starting) {
      return;
    }
    value = active;
    notifyListeners();
  }

  bool matches(GeoPoint destination) {
    final current = value;
    return current != null &&
        isActive &&
        current.destination.latitude == destination.latitude &&
        current.destination.longitude == destination.longitude;
  }

  Uri? get link {
    final token = _token;
    final expiry = value?.shareExpiresAt;
    if (token == null || expiry == null || !expiry.isAfter(DateTime.now())) {
      return null;
    }
    return Uri.parse(ApiConfig.baseUrl).resolve('/api/journeys/track/$token');
  }

  Future<Uri?> ensureLink() async {
    if (link != null) return link;
    final journey = value;
    if (journey == null || !isActive) return null;
    final updated = await service.refreshLink(journey.id);
    if (value?.id != journey.id) return null;
    _token = updated.shareToken;
    value = updated;
    notifyListeners();
    return link;
  }

  Future<void> start(
    GeoPoint destination,
    String name,
    List<int> contacts,
    bool medicalOnSos, {
    String originName = '',
    List<GeoPoint> routeGeometry = const [],
    double? remainingM,
    int? etaMinutes,
  }) async {
    if (kReleaseMode && Uri.parse(ApiConfig.baseUrl).scheme != 'https') {
      throw StateError('HTTPS required for journey sharing');
    }
    if (_starting || _ending) return;
    _starting = true;
    final generation = _generation;
    try {
      if (value != null) await end();
      if (_generation != generation) return;
      final journey = await service.start(
        destination: destination,
        destinationName: name,
        originName: originName,
        routeGeometry: routeGeometry,
        remainingM: remainingM,
        etaMinutes: etaMinutes,
        contactIds: contacts,
        medicalOnSos: medicalOnSos,
      );
      if (_generation != generation) return;
      value = journey;
      _token = journey.shareToken;
      _lastUpdate = null;
      notifyListeners();
    } finally {
      _starting = false;
    }
  }

  Future<void> update(
    GeoPoint point,
    Map<String, dynamic> progress, {
    bool force = false,
  }) async {
    final journey = value;
    final now = DateTime.now();
    if (journey == null ||
        _updating ||
        _ending ||
        (!force &&
            _lastUpdate != null &&
            now.difference(_lastUpdate!) < const Duration(seconds: 8))) {
      return;
    }
    _updating = true;
    _lastUpdate = now;
    try {
      final updated = await service.updateLocation(journey.id, point, progress);
      if (value?.id == journey.id) {
        value = updated.copyWith(shareToken: _token);
        notifyListeners();
      }
    } catch (_) {
      // A subsequent GPS fix retries. The caregiver retains the last known fix.
    } finally {
      _updating = false;
    }
  }

  Future<void> checkIn() async {
    final journey = value;
    if (journey != null && isActive) {
      final updated = await service.checkIn(journey.id);
      if (value?.id == journey.id) {
        value = updated.copyWith(shareToken: _token);
        notifyListeners();
      }
    } else {
      await service.recordCheckIn();
    }
  }

  Future<void> alert(String kind) async {
    final journey = value;
    if (journey != null) {
      final updated = await service.alert(journey.id, kind);
      if (value?.id == journey.id) {
        value = updated.copyWith(shareToken: _token);
        notifyListeners();
      }
    }
  }

  Future<void> updateContacts(List<int> contactIds) async {
    final journey = value;
    if (journey == null) return;
    final updated = await service.updateContacts(journey.id, contactIds);
    if (value?.id == journey.id) {
      value = updated.copyWith(shareToken: _token);
      notifyListeners();
    }
  }

  Future<void> end() async {
    final journey = value;
    if (journey == null || _ending) return;
    _ending = true;
    final generation = _generation;
    try {
      await service.end(journey.id);
      if (generation != _generation) return;
      value = null;
      _token = null;
      notifyListeners();
    } finally {
      _ending = false;
    }
  }

  void clear() {
    _generation++;
    value = null;
    _token = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }
}

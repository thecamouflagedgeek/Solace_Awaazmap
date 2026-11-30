import 'dart:async';

import 'package:awaazmap/models/voice_intent.dart';
import 'package:awaazmap/widgets/voice_commands.dart';
import 'package:awaazmap/screens/destination_screen.dart';
import 'package:awaazmap/screens/facilities_screen.dart';
import 'package:awaazmap/screens/transport_screen.dart';
import 'package:awaazmap/screens/navigation_screen.dart';
import 'package:awaazmap/models/route_model.dart';
import 'package:awaazmap/models/user_profile.dart';
import 'package:awaazmap/utils/coordinate_utils.dart';
import 'package:latlong2/latlong.dart';
import 'package:awaazmap/services/location_service.dart';
import 'package:geolocator/geolocator.dart';

import 'package:awaazmap/app.dart';
import 'package:awaazmap/config/app_routes.dart';
import 'package:awaazmap/screens/assistant_screen.dart';
import 'package:awaazmap/models/account.dart';
import 'package:awaazmap/providers/auth_provider.dart';
import 'package:awaazmap/services/auth_service.dart';
import 'package:awaazmap/providers/app_provider.dart';
import 'package:awaazmap/services/api_service.dart';
import 'package:awaazmap/services/storage_service.dart';
import 'package:awaazmap/screens/sos_screen.dart';
import 'package:awaazmap/services/sos_siren.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:awaazmap/providers/voice_provider.dart';
import 'package:awaazmap/services/cloud_voice_service.dart';
import 'package:awaazmap/services/audio_notification_service.dart';
import 'package:awaazmap/services/tts_service.dart';

class MemoryStorage extends StorageService {
  MemoryStorage({this.token = 'test-token'});
  String? saved;
  String? token;
  final voiceConsent = <int, bool>{};
  final savedTransit = <int, String>{};
  @override
  Future<String?> readSavedTransit(int accountId) async =>
      savedTransit[accountId];
  @override
  Future<void> saveTransit(int accountId, String routes) async =>
      savedTransit[accountId] = routes;
  @override
  Future<bool> readVoiceConsent(int accountId) async =>
      voiceConsent[accountId] ?? false;
  @override
  Future<void> saveVoiceConsent(int accountId, bool enabled) async =>
      voiceConsent[accountId] = enabled;
  @override
  Future<bool> readVoiceInteractionSounds() async => true;
  @override
  Future<void> saveVoiceInteractionSounds(bool enabled) async {}
  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> saveToken(String value) async => token = value;
  @override
  Future<void> clearToken() async => token = null;
  @override
  Future<void> saveLanguage(String language) async => saved = language;
}

class TestSosSiren implements SosSiren {
  final completion = StreamController<void>.broadcast();
  int plays = 0, stops = 0;
  bool disposed = false;
  bool blockPlayback = false;

  @override
  Stream<void> get completed => completion.stream;
  @override
  Future<void> play() async {
    plays++;
    if (blockPlayback) throw StateError('Playback blocked');
  }

  @override
  Future<void> stop() async => stops++;
  @override
  Future<void> dispose() async {
    disposed = true;
    await completion.close();
  }
}

class HealthyApi extends ApiService {
  @override
  Future<bool> healthy() async => true;

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    expect(method, 'POST');
    expect(path, '/emergency/sos');
    expect(data, {'user_id': 1});
    return <String, dynamic>{
      'id': 1,
      'user_id': 1,
      'created_at': '2026-01-01T00:00:00Z',
      'test_mode': true,
      'notification_status': 'simulated',
    } as T;
  }
}

class AccountApi extends ApiService {
  AccountApi({this.onboarded = true});
  bool onboarded;
  bool failLogin = false;
  int step = 0;
  String language = 'en';
  Json consent = {'blood_group': true};
  Json medical = const AccountMedical(
    bloodGroup: 'O+',
    history: 'Saved example history',
  ).toJson();
  final contacts = <Json>[];

  Json get identity => {
    'id': 1,
    'full_name': 'Kiran Test',
    'email': 'kiran@example.com',
    'phone': '+919800000001',
    'date_of_birth': '1996-04-12',
    'city': 'Pune',
    'preferred_language': language,
    'onboarding_completed': onboarded,
    'onboarding_step': step,
  };

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    if (path == '/auth/login' && failLogin) throw const ApiException(401);
    final result = switch ((method, path)) {
      ('GET', '/auth/me') => identity,
      ('POST', '/auth/register') || ('POST', '/auth/login') => {
        'access_token': 'test-token',
        'user': identity,
      },
      ('POST', '/auth/logout') => {'ok': true},
      ('GET', '/medical-id/me') => {
        'user': identity,
        'medical': medical,
        'accessibility': const AccountAccessibility().toJson(),
        'contacts': contacts,
        'consent': consent,
      },
      ('PUT', '/profiles/me/language') => _language(data as Json),
      ('PUT', '/profiles/me/medical') => medical = data as Json,
      ('PUT', '/consent/me') => consent = data as Json,
      ('PUT', '/consent/me/voice') => consent = {
        ...consent,
        'voice_processing': (data as Json)['voice_processing'],
      },
      ('POST', '/contacts') => _addContact(data as Json),
      ('POST', '/medical-id/share-preview') => _preview(),
      ('POST', '/profiles/me/onboarding/complete') => _finish(),
      ('POST', '/profiles/me/onboarding/progress/1') => _advance(1),
      ('POST', '/profiles/me/onboarding/progress/2') => _advance(2),
      _ => throw StateError('Unexpected request $method $path'),
    };
    return result as T;
  }

  Json _addContact(Json data) {
    final contact = {'id': contacts.length + 1, ...data};
    contacts.add(contact);
    return contact;
  }

  Json _preview() {
    if (consent['blood_group'] != true) throw const ApiException(403);
    return {
      'full_name': 'Kiran Test',
      'self_reported': true,
      'fields': {'blood_group': medical['blood_group']},
    };
  }

  Json _language(Json data) {
    language = data['preferred_language'] as String;
    return identity;
  }

  Json _advance(int value) {
    step = value;
    return identity;
  }

  Json _finish() {
    onboarded = true;
    return identity;
  }
}

class JourneyAccountApi extends AccountApi {
  JourneyAccountApi() {
    contacts.add({
      'id': 1,
      'contact_name': 'Mum',
      'relationship': 'Mother',
      'phone_number': '+919800000099',
      'is_primary': true,
    });
  }

  final requests = <(String, String)>[];
  late final activeJourney = <String, dynamic>{
    'id': 4,
    'user_id': 1,
    'destination': {'latitude': 19.05, 'longitude': 72.83},
    'current_location': {
      'latitude': 19.04,
      'longitude': 72.82,
      'accuracy_m': 12,
    },
    'route_geometry': [
      {'latitude': 19.04, 'longitude': 72.82},
      {'latitude': 19.045, 'longitude': 72.825},
      {'latitude': 19.05, 'longitude': 72.83},
    ],
    'destination_name': 'City Hospital',
    'origin_name': 'Bandra',
    'remaining_m': 3800,
    'eta_minutes': 12,
    'progress': 40,
    'contact_ids': [1],
    'status': 'active',
    'sharing_consent': true,
    'updated_at': DateTime.now().toIso8601String(),
    'share_token': 'test-share',
    'share_expires_at': DateTime.now()
        .add(const Duration(hours: 1))
        .toIso8601String(),
  };

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    requests.add((method, path));
    if ((method, path) == ('GET', '/journeys/active')) {
      return {'journey': activeJourney} as T;
    }
    if ((method, path) == ('GET', '/journeys/history')) {
      return {
        'journeys': [
          {
            'id': 3,
            'destination_name': 'To College',
            'status': 'ended',
            'started_at': DateTime.now()
                .subtract(const Duration(days: 1))
                .toIso8601String(),
          },
        ],
      } as T;
    }
    if ((method, path) == ('POST', '/journeys/4/check-in')) {
      return {
        ...activeJourney,
        'last_check_in': DateTime.now().toIso8601String(),
      } as T;
    }
    if ((method, path) == ('POST', '/journeys/4/link')) {
      return {...activeJourney, 'share_token': 'fresh-share'} as T;
    }
    return super.request<T>(
      method,
      path,
      data: data,
      query: query,
      receiveTimeout: receiveTimeout,
    );
  }
}

Future<AuthProvider> restoredAccount([
  AccountApi? api,
  MemoryStorage? storage,
]) async {
  final account = AuthProvider(
    AuthService(api ?? AccountApi()),
    storage ?? MemoryStorage(),
  );
  await account.restore();
  return account;
}

class FlakyContactApi extends AccountApi {
  bool cardFails = false;
  int contactStatus = 0;

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    if (path == '/medical-id/me' && cardFails) throw const ApiException(500);
    if (method == 'POST' && path == '/contacts' && contactStatus != 0) {
      throw ApiException(contactStatus);
    }
    return super.request<T>(
      method,
      path,
      data: data,
      query: query,
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
    );
  }
}

class PageCommandApi extends HealthyApi {
  PageCommandApi(this.reply);
  final Map<String, dynamic> reply;

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    if (path == '/voice/interpret') return reply as T;
    return super.request<T>(
      method,
      path,
      data: data,
      query: query,
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
    );
  }
}

class VoiceCommandApi extends HealthyApi {
  int commands = 0;

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    expect(method, 'POST');
    expect(path, '/voice/interpret');
    expect(data, {
      'transcript': 'Mujhe emergency help chahiye',
      'language': 'en-IN',
    });
    commands++;
    return {'intent': 'emergency_sos'} as T;
  }
}

class AssistantDeviceTts implements TtsService {
  int calls = 0;
  bool unavailable = false;

  @override
  Future<bool> isAvailable(String language) async => true;

  @override
  Future<void> stopSpeaking() async {}

  @override
  Future<void> speak(String text, String language) async {
    calls++;
    if (unavailable) throw StateError('Device voice unavailable');
  }
}

class AssistantVoiceProvider extends VoiceProvider {
  AssistantVoiceProvider({
    super.cloud,
    super.tts,
    super.savedCloudConsent,
    super.notifications,
  });
  int sentCues = 0;

  @override
  Future<void> signalSent() async => sentCues++;
}

class AssistantNotificationProbe extends AudioNotificationService {
  int replies = 0;

  @override
  Future<void> play(VoiceNotification notification) async {
    if (notification == VoiceNotification.responseReady) replies++;
  }
}

class AssistantTestVoice extends CloudVoiceService {
  AssistantTestVoice() : super(() => 'test-token');
  final spoken = <String>[];
  int plays = 0;
  bool blocked = false;
  int recordings = 0, stops = 0;

  @override
  Future<bool> begin() async {
    recordings++;
    return true;
  }

  @override
  Future<String> finish() async {
    stops++;
    return 'What documents do I need?';
  }

  @override
  Future<Uint8List> synthesize(String text, String language) async {
    spoken.add(text);
    return Uint8List(44);
  }

  @override
  Future<void> play(Uint8List wav) async {
    if (blocked) throw StateError('Media playback blocked');
    plays++;
  }
}

class AssistantApi extends HealthyApi {
  final requests = <Map<String, dynamic>>[];

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    expect(method, 'POST');
    expect(path, '/assistant/chat');
    final body = data as Map<String, dynamic>;
    expect(body['consent'], isTrue);
    requests.add(body);
    return {
      'answer': requests.length == 1
          ? 'Open the **official UDID portal**.'
          : 'Check the document checklist there.',
      'sources': [
        {'title': 'Official scheme page', 'url': 'https://depwd.gov.in'},
      ],
      'web_researched': true,
    } as T;
  }
}

class FacilityTestLocation extends LocationService {
  @override
  Future<Position?> current() async => Position(
    latitude: 18.51,
    longitude: 73.85,
    timestamp: DateTime.utc(2026),
    accuracy: 5,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

class GuidedTestLocation extends LocationService {
  final fixes = StreamController<Position>.broadcast();

  @override
  Future<bool> enable() async => true;

  @override
  Stream<Position> watch() => fixes.stream;

  void emit(double latitude, double longitude) => fixes.add(
    Position(
      latitude: latitude,
      longitude: longitude,
      timestamp: DateTime.utc(2026),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 45,
      headingAccuracy: 5,
      speed: 1,
      speedAccuracy: 0,
    ),
  );
}

class LiveFacilityApi extends HealthyApi {
  final queries = <Map<String, dynamic>>[];
  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    expect(method, 'GET');
    expect(path, '/facilities/live-nearby');
    queries.add(query!);
    final rows = [
      ('Nearby Pharmacy', 'pharmacy', 'yes', 105),
      ('OSM Station', 'station', 'limited', 240),
      ('Mapped Hospital', 'hospital', 'yes', 300),
    ];
    return {
      'results': [
        for (final (name, category, access, distance) in rows)
          if ((query['category'] == null || query['category'] == category) &&
              (query['step_free'] != true || access == 'yes'))
            {
              'id': 'F-way-$distance',
              'name': name,
              'category': category,
              'distance_m': distance,
              'accessibility_status': 'unknown',
              'accessibility_detail': access,
              'osm_url': 'https://www.openstreetmap.org/way/$distance',
              'location': {'latitude': 18.51, 'longitude': 73.85},
            },
      ],
    } as T;
  }
}

class NavigationApi extends HealthyApi {
  Json? routeRequest;
  String? routeError;

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    if (path == '/voice/interpret') {
      expect(method, 'POST');
      return {
        'intent': 'navigate',
        'origin': 'Bandra origin',
        'destination': 'Bandra',
        'requirements': ['wheelchair_accessible'],
      } as T;
    }
    if (path == '/facilities/live-nearby') {
      return {
        'results': [
          {
            'id': 'navig-hospital',
            'name': 'Mapped Hospital',
            'category': 'hospital',
            'location': {'latitude': 19.0554, 'longitude': 72.8409},
            'accessibility_status': 'unknown',
            'accessibility_detail': 'limited',
            'osm_url': 'https://www.openstreetmap.org/node/1',
          },
        ],
      } as T;
    }
    if (path == '/destinations/resolve') {
      expect(method, 'GET');
      final isOrigin = query?['q'] == 'Bandra origin';
      if (!isOrigin) expect(query?['q'], 'Bandra');
      return {
        'candidates': [
          {
            'name': isOrigin ? 'Bandra origin' : 'Bandra Station',
            'latitude': isOrigin ? 19.0544 : 19.0561304,
            'longitude': isOrigin ? 72.8406 : 72.840691,
            'distance_m': 190,
          },
        ],
      } as T;
    }
    expect(path, '/navigation/route');
    expect(receiveTimeout, const Duration(seconds: 25));
    expect(method, 'POST');
    routeRequest = data as Json;
    if (routeError != null) throw ApiException(404, code: routeError);
    final geometry = {
      'type': 'LineString',
      'coordinates': [
        [72.8406, 19.0544],
        [72.840691, 19.0561304],
      ],
    };
    return {
      'route_id': 'R-1',
      'distance_m': 220,
      'estimated_duration_min': 5,
      'geometry': geometry,
      'accessibility_status': 'unknown',
      'stairs_present': false,
      'ramps_available': 1,
      'unknown_segments': 3,
      'verified_segments': 0,
      'accessibility_sections': [
        {'status': 'unknown', 'geometry': geometry},
      ],
      'max_slope_percent': 4.2,
      'max_slope_source': 'dem',
      'steep_m': 120,
      'rough_surface_m': 35,
      'comparison': {
        'shortest': {'geometry': geometry, 'max_slope_percent': 11.0},
      },
      'instructions': [
        {'instruction': 'Walk towards Bandra Station', 'distance_m': 220},
      ],
    } as T;
  }
}

/// Like NavigationApi but answers after a delay, as a real network does, so a frame is
/// rendered while a search is in flight.
class SlowNavigationApi extends NavigationApi {
  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return super.request<T>(
      method,
      path,
      data: data,
      query: query,
      receiveTimeout: receiveTimeout,
    );
  }
}

/// Search that finds nothing, after a delay like a real network.
class NoMatchApi extends NavigationApi {
  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    if (path == '/destinations/resolve') {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      return {'candidates': <Object>[]} as T;
    }
    return super.request<T>(
      method,
      path,
      data: data,
      query: query,
      receiveTimeout: receiveTimeout,
    );
  }
}

class StationApi extends ApiService {
  StationApi({this.level = 'demo'});
  final String level;
  final calls = <String>[];
  final accessQueries = <Map<String, dynamic>>[];
  final queries = <Map<String, dynamic>>[];

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    calls.add(path);
    if (path == '/transport/stops') {
      queries.add(Map.of(query ?? const {}));
      return {
        'results': [
          {
            'stop_id': 'S1',
            'name': 'Test Station',
            'latitude': 19.05,
            'longitude': 72.84,
            'accessibility_status': 'unknown',
            'distance_m': 40,
          },
        ],
      } as T;
    }
    expect(path, '/transport/stops/S1/accessibility');
    accessQueries.add(Map.of(query ?? const {}));
    return {
      'stop': {
        'stop_id': 'S1',
        'name': 'Test Station',
        'latitude': 19.05,
        'longitude': 72.84,
        'accessibility_status': 'unknown',
      },
      'summary': {'step_free': level},
      'features': [
        {
          'type': 'lift',
          'status': 'available',
          'distance_m': 45,
          'direction': 'ne',
          'verified': false,
          'demo': true,
        },
        {
          'type': 'stairs',
          'status': 'avoid',
          'distance_m': 20,
          'direction': 'w',
          'verified': false,
          'demo': false,
        },
      ],
      'alternatives': [
        {
          'name': 'Accessible Stop',
          'straight_line_m': 120,
          'step_free_route': {'distance_m': 210, 'minutes': 4},
        },
      ],
      'access_route': null,
      'access_route_error': null,
      'help': {'phone': '139'},
    } as T;
  }
}

class TransitApi extends NavigationApi {
  final journeyRequests = <Json>[];

  Json _station(
    String name,
    String mode,
    String level, {
    List<String> features = const [],
  }) => {
    'id': 1,
    'name': name,
    'mode': mode,
    'latitude': 19.1,
    'longitude': 72.85,
    'level': level,
    'features': features,
    'stop_id': 'S-$name',
  };

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
    Duration? connectTimeout,
    Duration? receiveTimeout,
  }) async {
    if (path != '/transit/journeys') {
      return super.request<T>(
        method,
        path,
        data: data,
        query: query,
        receiveTimeout: receiveTimeout,
      );
    }
    journeyRequests.add(data as Json);
    final line = {
      'type': 'LineString',
      'coordinates': [
        [72.85, 19.28],
        [72.84, 19.12],
        [72.82, 19.05],
      ],
    };
    return {
      'journeys': [
        {
          'id': 'best',
          'minutes': 95,
          'changes': 1,
          'walk_m': 700,
          'relaxed_access': false,
          'accessibility': {
            'level': 'unknown',
            'step_free_requested': true,
            'issues': [
              {
                'code': 'unknown',
                'station': 'Andheri',
                'roles': ['alight', 'change'],
                'stop_id': 'S-Andheri',
              },
              {
                'code': 'not_accessible',
                'station': 'Bandra',
                'roles': ['alight'],
                'stop_id': 'S-Bandra',
              },
            ],
          },
          'geometry': line,
          'legs': [
            {
              'type': 'walk',
              'role': 'access',
              'distance_m': 300,
              'minutes': 5,
              'stairs_present': false,
              'instructions': [],
              'geometry': line,
              'to': _station(
                'Mira Road',
                'train',
                'reported',
                features: ['lift'],
              ),
            },
            {
              'type': 'ride',
              'mode': 'train',
              'line': 'Western Line (fast)',
              'ref': 'W',
              'towards': 'Churchgate',
              'stops': 3,
              'minutes': 32,
              'intermediate': ['Dahisar', 'Borivali'],
              'from': _station(
                'Mira Road',
                'train',
                'reported',
                features: ['lift'],
              ),
              'to': _station('Andheri', 'train', 'unknown'),
              'geometry': line,
            },
            {
              'type': 'walk',
              'role': 'transfer',
              'distance_m': 250,
              'minutes': 6,
              'stairs_present': true,
              'instructions': [],
              'geometry': line,
              'from': _station('Andheri', 'train', 'unknown'),
              'to': _station('Andheri Metro', 'metro', 'unknown'),
            },
            {
              'type': 'ride',
              'mode': 'metro',
              'line': 'Line 1 (Versova → Ghatkopar)',
              'ref': '1',
              'towards': 'Ghatkopar',
              'stops': 4,
              'minutes': 20,
              'intermediate': [],
              'from': _station('Andheri Metro', 'metro', 'unknown'),
              'to': _station('Marol Naka', 'metro', 'reported'),
              'geometry': line,
            },
            {
              'type': 'walk',
              'role': 'egress',
              'distance_m': 150,
              'minutes': 3,
              'stairs_present': false,
              'instructions': [],
              'geometry': line,
              'from': _station('Marol Naka', 'metro', 'reported'),
            },
          ],
        },
        {
          'id': 'no_train',
          'minutes': 130,
          'changes': 2,
          'walk_m': 1200,
          'relaxed_access': true,
          'accessibility': {
            'level': 'not_accessible',
            'step_free_requested': true,
            'issues': [],
          },
          'geometry': line,
          'legs': [
            {
              'type': 'walk',
              'role': 'access',
              'distance_m': 1200,
              'minutes': 22,
              'stairs_present': null,
              'error': 'unreachable',
              'instructions': [],
              'geometry': line,
              'to': _station('Dahisar East', 'metro', 'unknown'),
            },
            {
              'type': 'ride',
              'mode': 'metro',
              'line': 'Line 7',
              'ref': '7',
              'towards': 'Gundavali',
              'stops': 13,
              'minutes': 46,
              'intermediate': [],
              'from': _station('Dahisar East', 'metro', 'unknown'),
              'to': _station('Gundavali', 'metro', 'not_accessible'),
              'geometry': line,
            },
          ],
        },
      ],
      'limitations': ['no_timetable'],
    } as T;
  }
}

void main() {
  testWidgets('navigation advances a disclosed simulated route and cancels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final location = GuidedTestLocation();
    addTearDown(location.fixes.close);
    final api = NavigationApi();
    const request = NavigationRequest(
      source: GeoPoint(latitude: 19.0544, longitude: 72.8406),
      destination: GeoPoint(latitude: 19.0561304, longitude: 72.840691),
      language: 'en-IN',
      requirements: FunctionalRequirements(
        stepFree: true,
        wheelchairAccessible: false,
        avoidSteepSlopes: false,
      ),
    );
    const points = [LatLng(19.0544, 72.8406), LatLng(19.0561304, 72.840691)];
    const route = RouteModel(
      routeId: 'GPS test',
      distanceM: 220,
      estimatedDurationMin: 5,
      accessibilityStatus: AccessibilityStatus.unknown,
      geometry: points,
      instructions: [
        RouteInstruction(
          instruction: 'Walk to station',
          distanceM: 220,
          action: 'walk',
        ),
      ],
    );
    final plan = PlannedRoute(
      route,
      NavigationPlace('Bandra Station', points.last),
      request,
    );
    await tester.pumpWidget(
      AwaazMap(
        state: AppProvider(api, MemoryStorage()),
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute(
            settings: RouteSettings(arguments: plan),
            builder: (_) => NavigationScreen(location: location),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('SIMULATED MOVEMENT · PRESENTATION ONLY'), findsOneWidget);
    expect(find.text('220 m'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('220 m'), findsNothing);
    location.emit(19.055, 72.843);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('SIMULATED MOVEMENT · PRESENTATION ONLY'), findsOneWidget);
    expect(api.routeRequest, isNull);
    await tester.tap(find.text('End guidance'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('SIMULATED MOVEMENT · PRESENTATION ONLY'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('simulated movement confirms arrival at the route destination', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const start = LatLng(19.0544, 72.8406);
    const end = LatLng(19.05447, 72.8406);
    const request = NavigationRequest(
      source: GeoPoint(latitude: 19.0544, longitude: 72.8406),
      destination: GeoPoint(latitude: 19.05447, longitude: 72.8406),
      language: 'en-IN',
      requirements: FunctionalRequirements(
        stepFree: true,
        wheelchairAccessible: false,
        avoidSteepSlopes: false,
      ),
    );
    const route = RouteModel(
      routeId: 'arrival demo',
      distanceM: 8,
      estimatedDurationMin: 1,
      accessibilityStatus: AccessibilityStatus.unknown,
      geometry: [start, end],
      instructions: [
        RouteInstruction(instruction: 'Continue to destination', distanceM: 8),
      ],
    );
    await tester.pumpWidget(
      AwaazMap(
        state: AppProvider(NavigationApi(), MemoryStorage()),
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute(
            settings: RouteSettings(
              arguments: PlannedRoute(
                route,
                NavigationPlace('Clinic', end),
                request,
              ),
            ),
            builder: (_) => const NavigationScreen(),
          ),
        );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 2500));
    expect(find.text('Simulated presentation reached Clinic.'), findsOneWidget);
    expect(find.text('Stay on map'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('plans an accessible OSM route and starts live guidance', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = NavigationApi();
    final auth = await restoredAccount();
    final state = AppProvider(api, MemoryStorage())..preferStepFree = true;
    await tester.pumpWidget(
      AwaazMap(state: state, auth: auth, checkBackend: false),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .pushNamed('/destination');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Starting point'),
      'Bandra origin',
    );
    final query = find.widgetWithText(TextField, 'Destination');
    await tester.scrollUntilVisible(
      query,
      -140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.enterText(query, 'Bandra');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Bandra Station'),
      120,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Bandra Station'));
    await tester.pumpAndSettle();
    final plan = find.text('Find my route');
    await tester.scrollUntilVisible(
      plan,
      230,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect(api.routeRequest?['user_id'], isNull);
    expect((api.routeRequest?['requirements'] as Json)['step_free'], isTrue);
    expect(find.text('220 m'), findsOneWidget);
    // slope and surface hazards are shown, and what the shortest route would have climbed
    expect(
      find.text('Steepest section: about 4.2% (estimated from elevation data)'),
      findsOneWidget,
    );
    expect(
      find.text('120 m of this route is steep (6% or more)'),
      findsOneWidget,
    );
    expect(
      find.text(
        'The shortest route would climb up to 11%. This route avoids that.',
      ),
      findsOneWidget,
    );
    expect(find.text('35 m of rough or unpaved surface'), findsOneWidget);
    final compare = find.text('Compare shortest path');
    await tester.scrollUntilVisible(
      compare,
      215,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(compare);
    await tester.pumpAndSettle();
    expect(find.textContaining('Shortest path'), findsOneWidget);
    final start = find.text('Start guidance');
    await tester.scrollUntilVisible(
      start,
      210,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(start);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Walk towards Bandra Station'), findsOneWidget);
    expect(find.text('End guidance'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('one route microphone fills both points before planning', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = NavigationApi()..routeError = 'origin_outside_coverage';
    final state = AppProvider(api, MemoryStorage());
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute(
            builder: (_) => DestinationScreen(location: FacilityTestLocation()),
          ),
        );
    await tester.pumpAndSettle();
    expect(find.text('Try a Bandra pilot route'), findsNothing);
    expect(find.text('Pin start'), findsNothing);
    expect(find.text('Pin destination'), findsNothing);
    expect(find.text('Use map center'), findsNothing);
    await tester.tap(find.byTooltip('Microphone'));
    await tester.pumpAndSettle();
    tester
        .element(find.byType(DestinationScreen))
        .read<VoiceProvider>()
        .enterText(
          'I am at Bandra origin and want to go to Bandra using a wheelchair accessible route',
        );
    await tester.pumpAndSettle();
    final boxes = find.byType(TextField);
    expect(
      tester.widget<TextField>(boxes.at(0)).controller!.text,
      'Bandra origin',
    );
    expect(tester.widget<TextField>(boxes.at(1)).controller!.text, 'Bandra');
    await tester.tap(find.text('Find my route'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Your start is outside the mapped area'),
      findsOneWidget,
    );
    expect((api.routeRequest?['source'] as Json)['latitude'], 19.0544);
    api.routeError = null;
    await tester.tap(find.text('Find my route'));
    await tester.pumpAndSettle();
    expect(find.text('Start guidance'), findsOneWidget);
    expect(find.text('220 m'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('home, health, all named routes, and language selection', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final storage = MemoryStorage();
    final state = AppProvider(HealthyApi(), storage);
    await tester.pumpWidget(
      AwaazMap(state: state, auth: await restoredAccount()),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacementNamed('/home');
    await tester.pumpAndSettle();
    expect(find.text('Where would you like to go?'), findsOneWidget);
    await tester.tap(find.byTooltip('App status'));
    await tester.pumpAndSettle();
    expect(find.text('Backend connected'), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    for (final route in appRoutes(
      checkBackend: false,
    ).keys.where((route) => route != '/')) {
      navigator.pushNamed(route);
      await tester.pumpAndSettle();
      expect(find.byType(Scaffold), findsOneWidget, reason: route);
      expect(tester.takeException(), isNull, reason: route);
      navigator.pop();
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('Tap to speak'));
    await tester.pumpAndSettle();
    expect(find.text('How can we help you?'), findsOneWidget);
    await tester.tap(find.text('Navigate somewhere'));
    await tester.pumpAndSettle();
    expect(find.text('Directions'), findsOneWidget);
    expect(find.text('Mumbai step-free walking routes'), findsOneWidget);
    final findRoute = find.text('Find my route');
    await tester.scrollUntilVisible(
      findRoute,
      220,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(findRoute);
    await tester.pumpAndSettle();
    // With empty boxes the screen first tries to resolve a start, and this fake API cannot,
    // so the visible message is the connection one.
    expect(
      find.text(
        'The request could not be completed. Check your connection and try again.',
      ),
      findsOneWidget,
    );
    navigator.popUntil(ModalRoute.withName('/home'));
    await tester.pumpAndSettle();

    navigator.pushNamed('/settings');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('हिन्दी').last);
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('आप कहाँ जाना चाहेंगे?'), findsOneWidget);
    expect(storage.saved, 'hi');
    expect(find.text('सार्वजनिक परिवहन'), findsOneWidget);
    await tester.tap(find.byTooltip('बोलने के लिए टैप करें'));
    await tester.pumpAndSettle();
    expect(find.text('हम आपकी कैसे मदद कर सकते हैं?'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();

    navigator.pushNamed('/settings');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('मराठी').last);
    await tester.pumpAndSettle();
    expect(storage.saved, 'mr');
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.text('सार्वजनिक वाहतूक'), findsOneWidget);
    navigator.pushNamed('/navigation');
    await tester.pumpAndSettle();
    expect(find.text('मार्गदर्शन सुरू आहे'), findsOneWidget);
    expect(
      find.text('मार्ग शोधण्यापूर्वी सुरुवात आणि गंतव्य निवडा.'),
      findsOneWidget,
    );
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pushNamed('/sos');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Run Siren'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('Run siren opens the packet and supports stop and replay', (
    tester,
  ) async {
    final siren = TestSosSiren();
    var dialerOpens = 0;
    final state = AppProvider(HealthyApi(), MemoryStorage());
    final audio = (await tester.runAsync(
      () => rootBundle.load('assets/audio/sos_siren.wav'),
    ))!;
    expect(audio.lengthInBytes, 256044);
    expect(audio.getUint32(0), 0x52494646);

    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute(
        builder: (_) => SosScreen(
          createSiren: () => siren,
          openDialer: () async {
            dialerOpens++;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(dialerOpens, 0);
    expect(siren.plays, 0);
    await tester.tap(find.text('Run Siren'));
    await tester.pumpAndSettle();
    expect(siren.plays, 1);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Open dialer · 112'),
      ),
    );
    await tester.pumpAndSettle();
    expect(dialerOpens, 1);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Stop siren'),
      ),
    );
    await tester.pumpAndSettle();
    expect(siren.stops, 1);
    navigator.pop();
    await tester.pumpAndSettle();

    siren.blockPlayback = true;
    await tester.tap(find.text('Run Siren'));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('The siren could not play'), findsOneWidget);

    siren.blockPlayback = false;
    await tester.tap(find.text('Run Siren'));
    await tester.pumpAndSettle();
    siren.completion.add(null);
    await tester.pumpAndSettle();
    expect(find.text('Stop siren'), findsNothing);
    navigator.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Run Siren'));
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pop();
    await tester.pumpAndSettle();
    expect(siren.stops, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(siren.disposed, isTrue);
  });

  testWidgets('SOS shows the packet only after Run siren', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = AppProvider(HealthyApi(), MemoryStorage());
    final account = AccountApi();
    account.contacts.add(
      const AccountContact(
        1,
        'Primary Test Contact',
        'Sibling',
        '+919800000002',
        true,
      ).toJson()..['id'] = 1,
    );
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(account),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacementNamed('/home');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Emergency SOS'));
    await tester.tap(find.text('Emergency SOS'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.tap(find.text('Run Siren'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Primary Test Contact'), findsOneWidget);
    expect(find.text('O+'), findsWidgets);
    expect(
      tester.getTopLeft(find.text('Primary Test Contact')).dy,
      lessThan(tester.getTopLeft(find.text('Saved example history')).dy),
    );
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('simulated'), findsNothing);
    expect(find.textContaining('Incident'), findsNothing);
  });

  testWidgets('medical ID actions and share confirmation work on a phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = AccountApi();
    final state = AppProvider(HealthyApi(), MemoryStorage());
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(api),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.pushNamed('/profile');
    await tester.pumpAndSettle();
    expect(find.text('Kiran Test'), findsOneWidget);
    expect(find.text('O+'), findsOneWidget);
    await tester.tap(find.text('Share Medical ID'));
    await tester.pumpAndSettle();
    expect(find.text('Confirm and share'), findsOneWidget);
    expect(find.byType(SelectableText), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Medical history'));
    await tester.pumpAndSettle();
    final history = find.widgetWithText(TextFormField, 'Medical history');
    expect(history, findsOneWidget);
    await tester.enterText(history, 'Updated fictional history');
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(api.medical['medical_history'], 'Updated fictional history');

    await state.setLanguage('mr');
    await tester.pumpAndSettle();
    expect(find.text('वैद्यकीय ओळखपत्र शेअर करा'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('आपत्कालीन संपर्क'));
    await tester.pumpAndSettle();
    expect(navigator.canPop(), isTrue);
    expect(find.text('आपत्कालीन संपर्क जतन केलेले नाहीत'), findsOneWidget);
    await state.setLanguage('en');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add emergency contact'));
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('Full name', 'Test Contact'),
      ('Relationship', 'Friend'),
      ('Mobile number', '9800000009'),
    ]) {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.text('Test Contact'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.lock_outline));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Privacy and consent'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'Blood Group'));
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Save'));
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share Medical ID'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No saved information is permitted'),
      findsOneWidget,
    );
  });

  testWidgets(
    'Add emergency contact stays available when the saved list will not load',
    (tester) async {
      tester.view.physicalSize = const Size(600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = FlakyContactApi();
      final auth = await restoredAccount(api);
      api.cardFails = true;
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(HealthyApi(), MemoryStorage()),
          auth: auth,
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      unawaited(
        tester
            .state<NavigatorState>(find.byType(Navigator))
            .pushNamed('/contacts'),
      );
      await tester.pumpAndSettle();
      await auth.loadCard().catchError((_) {});
      await tester.pumpAndSettle();
      expect(find.text('Add emergency contact'), findsOneWidget);
      // The list failing to refresh after a save must not look like a failed save.
      await tester.tap(find.text('Add emergency contact'));
      await tester.pumpAndSettle();
      for (final (label, value) in [
        ('Full name', 'Asha Test'),
        ('Relationship', 'Sister'),
        ('Mobile number', '9800000010'),
      ]) {
        await tester.enterText(
          find.widgetWithText(TextFormField, label),
          value,
        );
      }
      await tester.tap(find.widgetWithText(FilledButton, 'Save'));
      await tester.pumpAndSettle();
      expect(api.contacts, hasLength(1));
      expect(find.byKey(const Key('editor-error')), findsNothing);
    },
  );

  testWidgets('a duplicate emergency contact explains itself next to Save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = FlakyContactApi()..contactStatus = 409;
    final auth = await restoredAccount(api);
    await tester.pumpWidget(
      AwaazMap(
        state: AppProvider(HealthyApi(), MemoryStorage()),
        auth: auth,
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    unawaited(
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushNamed('/contacts'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add emergency contact'));
    await tester.pumpAndSettle();
    for (final (label, value) in [
      ('Full name', 'Asha Test'),
      ('Relationship', 'Sister'),
      ('Mobile number', '9800000010'),
    ]) {
      await tester.enterText(find.widgetWithText(TextFormField, label), value);
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('editor-error')), findsOneWidget);
    expect(find.textContaining('already have a contact'), findsOneWidget);
  });

  for (final (reply, expected) in [
    ({'intent': 'open_page', 'page': 'settings'}, 'Settings'),
    ({'intent': 'open_page', 'page': 'contacts'}, 'Emergency contacts'),
  ]) {
    testWidgets('a spoken "${reply['page']}" command opens that page', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = await restoredAccount();
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(PageCommandApi(reply), MemoryStorage()),
          auth: auth,
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(Navigator));
      runVoiceCommand(
        context,
        VoiceIntent.fromJson(Map<String, dynamic>.from(reply)),
      );
      await tester.pumpAndSettle();
      expect(find.text(expected), findsWidgets);
      expect(find.byTooltip('Tap to speak'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 30));
    });
  }

  testWidgets('facility categories, step-free filter and details work', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = AppProvider(HealthyApi(), MemoryStorage());
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    final live = LiveFacilityApi();
    navigator.push(
      MaterialPageRoute(
        builder: (_) =>
            FacilitiesScreen(api: live, location: FacilityTestLocation()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('OSM Station'), findsOneWidget);
    expect(live.queries.single['lat'], isNull);
    await tester.tap(find.text('Use my location'));
    await tester.pumpAndSettle();
    expect(live.queries.last['lat'], 18.51);
    expect(live.queries.last['lon'], 73.85);
    await tester.tap(find.text('Step-free access only'));
    await tester.pumpAndSettle();
    expect(find.text('OSM Station'), findsNothing);
    await tester.tap(find.text('Pharmacies'));
    await tester.pumpAndSettle();
    expect(find.text('Mapped Hospital'), findsNothing);
    await tester.tap(find.text('Nearby Pharmacy'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Accessibility is based on OpenStreetMap'),
      findsOneWidget,
    );
    navigator.pop();
    await tester.pumpAndSettle();
    await state.setLanguage('hi');
    await tester.pumpAndSettle();
    expect(find.text('Nearby Pharmacy'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('registration validation, resumed onboarding and login', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(620, 1450);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final storage = MemoryStorage(token: null);
    final api = AccountApi(onboarded: false);
    final auth = await restoredAccount(api, storage);
    final state = AppProvider(HealthyApi(), storage);
    await tester.pumpWidget(
      AwaazMap(state: state, auth: auth, checkBackend: false),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Get Started'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    for (final (label, value) in [
      ('Full name', 'Kiran Test'),
      ('Email address', 'kiran@example.com'),
      ('Mobile number', '9800000001'),
      ('City', 'Pune'),
      ('Password', 'Fictional123456'),
      ('Confirm password', 'Fictional123456'),
    ]) {
      await tester.enterText(
        find.widgetWithText(TextFormField, label).first,
        value,
      );
    }
    await tester.tap(find.widgetWithText(TextFormField, 'Date of birth'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('12'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(storage.token, 'test-token');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    final restarted = await restoredAccount(api, storage);
    expect(restarted.user?.onboardingStep, 1);
    await tester.tap(find.text('Continue or skip medical details'));
    await tester.pumpAndSettle();
    final consent = find.widgetWithText(
      SwitchListTile,
      'Awaaz AI voice and chat',
    );
    await tester.ensureVisible(consent);
    await tester.tap(consent);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Open Home'));
    await tester.tap(find.text('Open Home'));
    await tester.pumpAndSettle();
    expect(find.text('Kiran'), findsOneWidget);
    expect(auth.voiceConsent, isTrue);
    expect((await restoredAccount(api, storage)).voiceConsent, isTrue);
    expect(await storage.readVoiceConsent(auth.user!.id + 1), isFalse);
    await auth.logout();
    await tester.pumpAndSettle();
    final nav = tester.state<NavigatorState>(find.byType(Navigator));
    nav.pushNamedAndRemoveUntil('/auth', (_) => false);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Mobile number or email'),
      'kiran@example.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'Fictional123456',
    );
    api.failLogin = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(
      find.text('Check your email or mobile number and password.'),
      findsOneWidget,
    );
    api.failLogin = false;
    await tester.tap(find.widgetWithText(FilledButton, 'Log in'));
    await tester.pumpAndSettle();
    expect(find.text('Kiran'), findsOneWidget);
  });

  testWidgets(
    'help chooser opens voice-enabled screens without inline controls',
    (tester) async {
      tester.view.physicalSize = const Size(600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = await restoredAccount();
      await auth.setVoiceConsent(true);
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(HealthyApi(), MemoryStorage()),
          auth: auth,
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tap to speak'));
      await tester.pumpAndSettle();
      // The home microphone is a spoken-command panel with page shortcuts below it.
      expect(find.byIcon(Icons.mic), findsOneWidget);
      expect(find.textContaining('open settings'), findsOneWidget);
      await tester.tap(find.text('Talk to Awaaz AI'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.mic), findsOneWidget);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Tap to speak'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Navigate somewhere'));
      await tester.pumpAndSettle();
      expect(find.byType(DestinationScreen), findsOneWidget);
    },
  );

  testWidgets('assistant sends consented chat and retains follow-up context', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = AssistantApi();
    final cloud = AssistantTestVoice();
    final deviceTts = AssistantDeviceTts();
    final notificationProbe = AssistantNotificationProbe();
    final auth = await restoredAccount();
    final voice = AssistantVoiceProvider(
      cloud: cloud,
      tts: deviceTts,
      notifications: notificationProbe,
      savedCloudConsent: () => auth.voiceConsent,
    );
    addTearDown(voice.dispose);
    final state = AppProvider(HealthyApi(), MemoryStorage());
    await tester.pumpWidget(
      AwaazMap(state: state, auth: auth, checkBackend: false),
    );
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push<void>(
      MaterialPageRoute(
        builder: (_) => ChangeNotifierProvider<VoiceProvider>.value(
          value: voice,
          child: AssistantScreen(api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.requests, isEmpty);
    expect(find.byIcon(Icons.mic), findsOneWidget);
    expect(find.text('Enable Awaaz AI in Settings'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.mic));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(SwitchListTile, 'Awaaz AI voice and chat'),
    );
    await tester.pumpAndSettle();
    expect(auth.voiceConsent, isTrue);
    navigator.pop();
    await tester.pumpAndSettle();
    expect(cloud.recordings, 1);
    expect(voice.state, VoiceState.listening);
    expect(api.requests, isEmpty);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'How do I apply for UDID?');
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(voice.sentCues, 1);
    expect(notificationProbe.replies, 1);
    expect(find.text('Open the official UDID portal.'), findsOneWidget);
    expect(find.text('Official scheme page'), findsOneWidget);
    expect(cloud.spoken, isEmpty);
    final assistantContext = tester.element(find.byType(AssistantScreen));
    expect(assistantContext.read<VoiceProvider>(), same(voice));
    expect(ModalRoute.of(assistantContext)?.isCurrent, isTrue);
    expect(voice.canReplay, isTrue);
    expect(deviceTts.calls, 1);
    deviceTts.unavailable = true;
    cloud.blocked = true;
    await tester.tap(find.byIcon(Icons.mic));
    await tester.pumpAndSettle();
    expect(cloud.recordings, 2);
    expect(api.requests, hasLength(1));
    await tester.tap(find.byIcon(Icons.stop));
    await tester.pumpAndSettle();
    expect(cloud.stops, 1);
    expect(api.requests, hasLength(2));
    expect(voice.sentCues, 2);
    expect(notificationProbe.replies, 2);
    expect(api.requests.last['messages'], [
      {'role': 'user', 'content': 'How do I apply for UDID?'},
      {'role': 'assistant', 'content': 'Open the official UDID portal.'},
      {'role': 'user', 'content': 'What documents do I need?'},
    ]);
    expect(find.text('Check the document checklist there.'), findsOneWidget);
    expect(voice.cloudEnabled, isTrue);
    expect(deviceTts.calls, 2);
    expect(cloud.spoken, ['Check the document checklist there.']);
    expect(cloud.plays, 0);
    expect(
      find.text('Audio could not play. Use Read answer aloud to retry.'),
      findsOneWidget,
    );
    cloud.blocked = false;
    final retry = find.byTooltip('Read answer aloud').last;
    await tester.ensureVisible(retry);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(cloud.plays, 1);
    expect(cloud.spoken, hasLength(2));
    expect(deviceTts.calls, 3);
    await auth.setVoiceConsent(false);
    await tester.pumpAndSettle();
    expect(find.text('Enable Awaaz AI in Settings'), findsOneWidget);
    expect(voice.cloudEnabled, isFalse);
    expect(find.byIcon(Icons.mic), findsOneWidget);
  });

  testWidgets('a typed destination is used when Find my route is pressed', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = NavigationApi();
    final state = AppProvider(api, MemoryStorage())..preferStepFree = true;
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .pushNamed('/destination');
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Starting point'),
      'Bandra origin',
    );
    // Type a place but never tap a suggestion or the search key.
    await tester.enterText(
      find.widgetWithText(TextField, 'Destination'),
      'Bandra',
    );
    final plan = find.text('Find my route');
    await tester.scrollUntilVisible(
      plan,
      230,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(plan);
    await tester.pumpAndSettle();
    expect((api.routeRequest?['destination'] as Json)['latitude'], 19.0561304);
    expect(find.text('220 m'), findsOneWidget);
  });

  testWidgets(
    'transport screen shows station access, where it is, and a way around steps',
    (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(HealthyApi(), MemoryStorage()),
          auth: await restoredAccount(),
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      final api = StationApi();
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute(builder: (_) => TransportScreen(api: api)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Test Station'), findsWidgets);
      expect(
        find.text('Demonstration data only, not verified'),
        findsOneWidget,
      );
      expect(find.text('Lift'), findsWidgets);
      expect(find.text('45 m north-east of the stop'), findsOneWidget);
      expect(find.text('Demo data'), findsOneWidget);
      expect(find.text('Stairs (avoid)'), findsOneWidget);
      expect(find.text('20 m west of the stop'), findsOneWidget);
      expect(find.text('Getting there without steps'), findsOneWidget);
      expect(find.text('Accessible Stop'), findsOneWidget);
      expect(find.text('210 m step-free walk, about 4 min'), findsOneWidget);
      expect(find.text('Call 139 (Indian Railways helpline)'), findsNothing);
      expect(api.calls, [
        '/transport/stops',
        '/transport/stops/S1/accessibility',
      ]);
    },
  );

  testWidgets('transport screen never calls an unverified station verified', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AwaazMap(
        state: AppProvider(HealthyApi(), MemoryStorage()),
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(
          MaterialPageRoute(
            builder: (_) => TransportScreen(api: StationApi(level: 'unknown')),
          ),
        );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Step-free access unknown. Ask station staff before you travel.',
      ),
      findsOneWidget,
    );
    expect(find.text('Step-free access verified on site'), findsNothing);
  });

  testWidgets(
    'transport screen filters stops by train, metro, bus and shows mode',
    (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(HealthyApi(), MemoryStorage()),
          auth: await restoredAccount(),
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      final api = StationApi();
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(MaterialPageRoute(builder: (_) => TransportScreen(api: api)));
      await tester.pumpAndSettle();
      expect(api.queries.first['mode'], 'metro');
      await tester.tap(find.byKey(const Key('tab-train')));
      await tester.pumpAndSettle();
      expect(api.queries.last['mode'], 'train');
      // the list is collapsed once a station is showing, so its details are visible right away
      expect(find.text('Getting there without steps'), findsOneWidget);
      expect(find.widgetWithText(FilterChip, 'Bus'), findsNothing);
      await tester.tap(find.text('Choose a station or stop'));
      await tester.pumpAndSettle();
      for (final mode in ['All', 'Metro', 'Bus', 'Ferry']) {
        expect(
          find.widgetWithText(FilterChip, mode),
          findsOneWidget,
          reason: mode,
        );
      }
      await tester.tap(find.widgetWithText(FilterChip, 'Bus'));
      await tester.pumpAndSettle();
      expect(api.queries.last['mode'], 'bus');
      if (find.widgetWithText(FilterChip, 'All').evaluate().isEmpty) {
        await tester.tap(find.text('Choose a station or stop'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.widgetWithText(FilterChip, 'All'));
      await tester.pumpAndSettle();
      expect(api.queries.last.containsKey('mode'), isFalse);
    },
  );

  testWidgets('the keyboard stays open while suggestions load as you type', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = SlowNavigationApi();
    final state = AppProvider(api, MemoryStorage())..preferStepFree = true;
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .pushNamed('/destination');
    await tester.pumpAndSettle();
    final box = find.widgetWithText(TextField, 'Destination');
    await tester.tap(box);
    await tester.pump();
    await tester.enterText(box, 'Bandra');
    expect(tester.testTextInput.isVisible, isTrue);
    // The debounced search starts and its progress bar is on screen; typing must not lose focus.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      find.byType(LinearProgressIndicator),
      findsWidgets,
      reason: 'search not in flight',
    );
    expect(
      tester.testTextInput.isVisible,
      isTrue,
      reason: 'keyboard was dismissed',
    );
    expect(
      tester.widget<TextField>(box).focusNode?.hasFocus,
      isTrue,
      reason: 'destination box lost focus',
    );
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(find.text('Bandra Station'), findsOneWidget); // suggestion arrived
  });

  testWidgets(
    'public transport option shows journeys, station access and alternatives',
    (tester) async {
      tester.view.physicalSize = const Size(900, 3200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = TransitApi();
      final storage = MemoryStorage();
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(api, storage)..preferStepFree = true,
          auth: await restoredAccount(),
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(Scaffold).first)).push(
        MaterialPageRoute(builder: (_) => TransportScreen(api: StationApi())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Plan a Transit Journey'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SegmentedButton<bool>>(find.byKey(const Key('travel-mode')))
            .selected,
        {true},
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Starting point'),
        'Bandra origin',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Destination'),
        'Bandra',
      );
      await tester.tap(find.text('Find my route'));
      await tester.pumpAndSettle();

      expect(api.journeyRequests, hasLength(1));
      expect(
        (api.journeyRequests.single['requirements'] as Json)['step_free'],
        isTrue,
      );
      expect(find.text('Public transport journey'), findsOneWidget);
      // options (alternatives) are offered as chips
      expect(find.byKey(const Key('journey-0')), findsOneWidget);
      expect(find.byKey(const Key('journey-1')), findsOneWidget);
      expect(find.textContaining('Best step-free option'), findsOneWidget);
      expect(find.textContaining('Without trains'), findsOneWidget);
      // rides and their stations
      expect(find.textContaining('Western Line (fast)'), findsOneWidget);
      expect(find.text('towards Churchgate'), findsOneWidget);
      expect(find.text('Mira Road → Andheri'), findsOneWidget);
      expect(find.text('3 stops · 32 min'), findsOneWidget);
      expect(find.text('Board: Mira Road'), findsWidgets);
      expect(find.text('Step-free access reported'), findsWidgets);
      expect(find.text('Step-free access unknown'), findsWidgets);
      // honest warnings
      expect(find.text('Check before you travel'), findsOneWidget);
      expect(
        find.textContaining('Andheri: no step-free information'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Bandra: not step-free in map data'),
        findsOneWidget,
      );
      expect(
        find.text('Stairs on this walk'),
        findsOneWidget,
      ); // the change at Andheri
      expect(find.textContaining('Times are estimates'), findsOneWidget);

      // an alternative that cannot avoid an inaccessible station says so
      await tester.tap(find.byKey(const Key('journey-1')));
      await tester.pumpAndSettle();
      expect(
        find.textContaining(
          'Every option uses a station that is not step-free',
        ),
        findsOneWidget,
      );
      expect(
        find.text('No walking route found here; straight-line estimate'),
        findsOneWidget,
      );
      expect(find.text('Not step-free'), findsWidgets);
      await tester.ensureVisible(find.text('Save route'));
      await tester.tap(find.text('Save route'));
      await tester.pumpAndSettle();
      expect(storage.savedTransit[1], contains('Bandra Station'));
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      navigator.pop();
      await tester.pumpAndSettle();
      navigator.pop();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Saved Routes'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bandra Station'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, 'Bandra origin'), findsOneWidget);
      expect(find.widgetWithText(TextField, 'Bandra Station'), findsOneWidget);
    },
  );

  testWidgets('walking stays the default and plans a walking route', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = TransitApi();
    await tester.pumpWidget(
      AwaazMap(
        state: AppProvider(api, MemoryStorage()),
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .pushNamed('/destination');
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SegmentedButton<bool>>(find.byKey(const Key('travel-mode')))
          .selected,
      {false},
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Starting point'),
      'Bandra origin',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Destination'),
      'Bandra',
    );
    await tester.tap(find.text('Find my route'));
    await tester.pumpAndSettle();
    expect(api.journeyRequests, isEmpty);
    expect(find.text('Start guidance'), findsOneWidget);
  });

  testWidgets(
    'an error message is visible on a phone, not hidden behind the button',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = NavigationApi()..routeError = 'too_far';
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(api, MemoryStorage()),
          auth: await restoredAccount(),
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      Navigator.of(tester.element(find.byType(Scaffold).first))
          .pushNamed('/destination');
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Starting point'),
        'Bandra',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Destination'),
        'Bandra',
      );
      await tester.tap(find.text('Find my route'));
      await tester.pumpAndSettle();
      final message = find.textContaining('too far to walk');
      expect(message, findsOneWidget);
      final buttonTop = tester.getTopLeft(find.text('Find my route')).dy;
      expect(
        tester.getCenter(message).dy,
        lessThan(buttonTop - 20),
        reason: 'the error is behind the Find my route button',
      );
    },
  );

  testWidgets(
    'transport screen starts from the device location when available',
    (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(HealthyApi(), MemoryStorage()),
          auth: await restoredAccount(),
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      final api = StationApi();
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .push(
            MaterialPageRoute(
              builder: (_) =>
                  TransportScreen(api: api, location: FacilityTestLocation()),
            ),
          );
      await tester.pumpAndSettle();
      expect(
        api.queries.first['lat'],
        18.51,
      ); // the device, not the middle of Mumbai
      expect(api.queries.first['lon'], 73.85);
      expect(
        api.accessQueries.single['from_lat'],
        18.51,
      ); // so a step-free walk to the station is offered
    },
  );

  testWidgets('the keyboard stays open while "no match" messages come and go', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      AwaazMap(
        state: AppProvider(NoMatchApi(), MemoryStorage()),
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    Navigator.of(tester.element(find.byType(Scaffold).first))
        .pushNamed('/destination');
    await tester.pumpAndSettle();
    final box = find.widgetWithText(TextField, 'Destination');
    await tester.tap(box);
    await tester.pump();
    var typed = '';
    for (final ch in 'bandtstan'.split('')) {
      typed += ch;
      await tester.enterText(box, typed);
      expect(
        tester.testTextInput.isVisible,
        isTrue,
        reason: 'closed after typing "$typed"',
      );
      // let the debounced search start, run, and finish between keystrokes
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        tester.testTextInput.isVisible,
        isTrue,
        reason: 'closed during search for "$typed"',
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.testTextInput.isVisible,
        isTrue,
        reason: 'closed when result arrived for "$typed"',
      );
    }
    expect(find.textContaining('No matching place'), findsOneWidget);
    expect(tester.widget<TextField>(box).focusNode?.hasFocus, isTrue);
  });

  testWidgets(
    'journey page shows live route, contacts, quick actions and history',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = JourneyAccountApi();
      await tester.pumpWidget(
        AwaazMap(
          state: AppProvider(HealthyApi(), MemoryStorage()),
          auth: await restoredAccount(api),
          checkBackend: false,
        ),
      );
      await tester.pumpAndSettle();
      tester
          .state<NavigatorState>(find.byType(Navigator))
          .pushNamed('/journey-sharing');
      await tester.pumpAndSettle();
      expect(find.text('Live Journey in Progress'), findsOneWidget);
      expect(find.textContaining('City Hospital'), findsNWidgets(2));
      expect(find.text('12 min'), findsOneWidget);
      expect(find.text('3.8 km'), findsOneWidget);
      expect(find.text('Mum'), findsOneWidget);
      expect(find.text('Quick Actions'), findsOneWidget);
      expect(find.text('Recent Shares'), findsOneWidget);
      expect(api.requests, contains(('GET', '/journeys/history')));
      await tester.ensureVisible(find.text('Send Check-in'));
      await tester.tap(find.text('Send Check-in'));
      await tester.pumpAndSettle();
      expect(api.requests, contains(('POST', '/journeys/4/check-in')));
    },
  );
}

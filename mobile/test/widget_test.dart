import 'package:awaazmap/app.dart';
import 'package:awaazmap/config/app_routes.dart';
import 'package:awaazmap/screens/assistant_screen.dart';
import 'package:awaazmap/models/account.dart';
import 'package:awaazmap/providers/auth_provider.dart';
import 'package:awaazmap/services/auth_service.dart';
import 'package:awaazmap/providers/app_provider.dart';
import 'package:awaazmap/services/api_service.dart';
import 'package:awaazmap/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryStorage extends StorageService {
  MemoryStorage({this.token = 'test-token'});
  String? saved;
  String? token;
  @override
  Future<String?> readToken() async => token;
  @override
  Future<void> saveToken(String value) async => token = value;
  @override
  Future<void> clearToken() async => token = null;
  @override
  Future<void> saveLanguage(String language) async => saved = language;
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

class VoiceCommandApi extends HealthyApi {
  int commands = 0;

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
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

class AssistantApi extends HealthyApi {
  final requests = <Map<String, dynamic>>[];

  @override
  Future<T> request<T>(
    String method,
    String path, {
    Object? data,
    Map<String, dynamic>? query,
  }) async {
    expect(method, 'POST');
    expect(path, '/assistant/chat');
    final body = data as Map<String, dynamic>;
    expect(body['consent'], isTrue);
    requests.add(body);
    return {
      'answer': requests.length == 1
          ? 'Open the official UDID portal.'
          : 'Check the document checklist there.',
      'sources': [
        {'title': 'Official scheme page', 'url': 'https://depwd.gov.in'},
      ],
      'web_researched': true,
    } as T;
  }
}

void main() {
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
    expect(find.text('Plan your route'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'Gateway of India');
    await tester.tap(find.text('View sample route'));
    await tester.pumpAndSettle();
    expect(find.text('Gateway of India'), findsOneWidget);
    expect(find.text('Accessibility unknown'), findsOneWidget);
    await tester.tap(find.text('Preview navigation'));
    await tester.pumpAndSettle();
    expect(find.text('Navigating'), findsOneWidget);
    expect(find.text('Illustrative route · GPS off'), findsOneWidget);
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
    expect(find.text('औषधांच्या दुकानानंतर उजवीकडे वळा.'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    navigator.pushNamed('/sos');
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS ची चाचणी करा'));
    await tester.pumpAndSettle();
    expect(find.text('घटना 1: चाचणी पूर्ण झाली.'), findsOneWidget);
  });

  testWidgets('manual SOS exposes an explicit simulated result', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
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
    tester
        .state<NavigatorState>(find.byType(Navigator))
        .pushReplacementNamed('/home');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Emergency SOS'));
    await tester.tap(find.text('Emergency SOS'));
    await tester.pumpAndSettle();
    expect(
      find.text('Emergency test mode. Calls and alerts are disabled.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Run simulated SOS'));
    await tester.pumpAndSettle();
    expect(find.text('Incident 1: simulated.'), findsOneWidget);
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
      ('Mobile number with country code', '+919800000009'),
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
    navigator.pushNamed('/facilities');
    await tester.pumpAndSettle();
    expect(find.text('Central Metro Station'), findsOneWidget);
    await tester.tap(find.text('Step-free access only'));
    await tester.pumpAndSettle();
    expect(find.text('Central Metro Station'), findsNothing);
    await tester.tap(find.text('Pharmacies'));
    await tester.pumpAndSettle();
    expect(find.text('City General Hospital'), findsNothing);
    await tester.tap(find.text('Apollo Pharmacy'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This is a sample listing.'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();
    await state.setLanguage('hi');
    await tester.pumpAndSettle();
    expect(find.text('अपोलो फ़ार्मेसी'), findsOneWidget);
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
      ('Mobile number with country code', '+919800000001'),
      ('Date of birth (YYYY-MM-DD)', '1996-04-12'),
      ('City', 'Pune'),
      ('Password', 'Fictional123456'),
      ('Confirm password', 'Fictional123456'),
    ]) {
      await tester.enterText(
        find.widgetWithText(TextFormField, label).first,
        value,
      );
    }
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();
    expect(storage.token, 'test-token');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    final restarted = await restoredAccount(api, storage);
    expect(restarted.user?.onboardingStep, 1);
    await tester.tap(find.text('Continue or skip medical details'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Open Home'));
    await tester.pumpAndSettle();
    expect(find.text('Kiran'), findsOneWidget);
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

  testWidgets('typed emergency command opens SOS without sending an incident', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = VoiceCommandApi();
    final state = AppProvider(api, MemoryStorage());
    await tester.pumpWidget(
      AwaazMap(
        state: state,
        auth: await restoredAccount(),
        checkBackend: false,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tap to speak'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Type a command or destination'),
      'Mujhe emergency help chahiye',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Use voice choice'));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Use voice choice'),
          )
          .onPressed,
      isNotNull,
    );
    await tester.tap(find.text('Use voice choice'));
    await tester.pumpAndSettle();
    expect(api.commands, 1);
    expect(find.text('Run simulated SOS'), findsOneWidget);
  });

  testWidgets('assistant sends consented chat and retains follow-up context', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = AssistantApi();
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
    navigator.push<void>(
      MaterialPageRoute(builder: (_) => AssistantScreen(api: api)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Use Sarvam cloud voice'), findsNothing);
    await tester.tap(find.byIcon(Icons.mic));
    await tester.pumpAndSettle();
    expect(find.text('Voice input and playback'), findsOneWidget);
    navigator.pop();
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField), 'How do I apply for UDID?');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(api.requests, isEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await tester.pumpAndSettle();
    expect(find.text('Open the official UDID portal.'), findsOneWidget);
    expect(find.text('Official scheme page'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'What documents do I need?');
    await tester.tap(find.byTooltip('Send message'));
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(2));
    expect(api.requests.last['messages'], [
      {'role': 'user', 'content': 'How do I apply for UDID?'},
      {'role': 'assistant', 'content': 'Open the official UDID portal.'},
      {'role': 'user', 'content': 'What documents do I need?'},
    ]);
    expect(find.text('Check the document checklist there.'), findsOneWidget);
  });
}

import 'package:awaazmap/app.dart';
import 'package:awaazmap/config/app_routes.dart';
import 'package:awaazmap/providers/app_provider.dart';
import 'package:awaazmap/services/api_service.dart';
import 'package:awaazmap/services/storage_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class MemoryStorage extends StorageService {
  String? saved;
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
    await tester.pumpWidget(AwaazMap(state: state));
    await tester.pumpAndSettle();
    expect(find.text('Where would you like to go?'), findsOneWidget);
    expect(find.text('Backend connected'), findsOneWidget);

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

    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('हिन्दी').last);
    await tester.pumpAndSettle();
    expect(find.text('आप कहाँ जाना चाहेंगे?'), findsOneWidget);
    expect(storage.saved, 'hi');
  });

  testWidgets('manual SOS exposes an explicit simulated result', (
    tester,
  ) async {
    final state = AppProvider(HealthyApi(), MemoryStorage());
    await tester.pumpWidget(AwaazMap(state: state, checkBackend: false));
    await tester.pumpAndSettle();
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
}

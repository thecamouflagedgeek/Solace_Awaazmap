import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:awaazmap/l10n/app_localizations.dart';
import 'package:awaazmap/widgets/birth_date_field.dart';
import 'package:awaazmap/widgets/country_phone_field.dart';

Widget host(Widget child) => MaterialApp(
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(
    body: Form(child: Material(child: child)),
  ),
);

void main() {
  test('splitPhone reads the country code and national number', () {
    expect(splitPhone('+919800000001').$1.iso, 'IN');
    expect(splitPhone('+919800000001').$2, '9800000001');
    expect(splitPhone('+447911123456').$1.iso, 'GB');
    expect(
      splitPhone('+14155550100').$1.iso,
      'US',
    ); // shared +1 -> first listed
    expect(splitPhone('+9715012345678').$1.iso, 'AE');
    expect(splitPhone('').$1.iso, 'IN'); // India is the default
    expect(splitPhone(null).$2, '');
  });

  testWidgets('phone field combines the chosen country and digits', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      host(
        CountryPhoneField(
          controller: controller,
          label: 'Mobile number',
          validate: (_) => null,
        ),
      ),
    );
    expect(find.textContaining('+91'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '98000 00001abc');
    expect(controller.text, '+919800000001'); // non-digits are dropped

    await tester.tap(find.byKey(const Key('country-code-button')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      ),
      'united k',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('United Kingdom'));
    await tester.pumpAndSettle();
    expect(controller.text, '+449800000001');
    expect(find.textContaining('+44'), findsOneWidget);
  });

  testWidgets('phone field shows an existing value split correctly', (
    tester,
  ) async {
    final controller = TextEditingController(text: '+447911123456');
    await tester.pumpWidget(
      host(
        CountryPhoneField(
          controller: controller,
          label: 'Mobile number',
          validate: (_) => null,
        ),
      ),
    );
    expect(find.text('7911123456'), findsOneWidget);
    expect(find.textContaining('+44'), findsOneWidget);
  });

  testWidgets('birth date is chosen from a calendar, not typed', (
    tester,
  ) async {
    final controller = TextEditingController(text: '1996-04-12');
    await tester.pumpWidget(
      host(BirthDateField(controller: controller, label: 'Date of birth')),
    );
    await tester.tap(find.byIcon(Icons.calendar_month));
    await tester.pumpAndSettle();
    expect(find.byType(CalendarDatePicker), findsOneWidget);
    await tester.tap(find.text('20'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(controller.text, '1996-04-20');
  });

  testWidgets('birth date field is read-only and rejects empty', (
    tester,
  ) async {
    final controller = TextEditingController();
    final key = GlobalKey<FormState>();
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Form(
            key: key,
            child: BirthDateField(
              controller: controller,
              label: 'Date of birth',
            ),
          ),
        ),
      ),
    );
    expect(key.currentState!.validate(), isFalse);
    controller.text = '2999-01-01'; // the future is not a birth date
    expect(key.currentState!.validate(), isFalse);
    controller.text = '1990-05-05';
    expect(key.currentState!.validate(), isTrue);
  });
}

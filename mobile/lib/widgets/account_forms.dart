import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/app_provider.dart';
import '../services/api_service.dart';

Future<void> applyAccountLanguage(AppProvider app, String language) async {
  try {
    await app.setLanguage(language);
  } on Exception {
    // AppProvider still applies the locale in memory.
  }
}

String accountError(Object error, AppLocalizations l, {bool login = false}) =>
    switch ((error is ApiException ? error.statusCode : null)) {
      401 => login ? l.accountBadCredentials : l.accountExpired,
      403 => l.accountNoConsent,
      409 => l.accountConflict,
      422 => l.accountInvalid,
      429 => l.accountRateLimit,
      _ => l.accountUnavailable,
    };

String? phoneError(String? value, AppLocalizations l) =>
    RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(value?.trim() ?? '')
    ? null
    : l.accountPhoneRule;

Widget accountField(
  TextEditingController controller,
  String label,
  AppLocalizations l, {
  bool required = true,
  TextInputType? keyboard,
  String? Function(String?)? validate,
  int lines = 1,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 8),
  child: TextFormField(
    controller: controller,
    maxLength: lines > 1 ? 4000 : null,
    maxLines: lines,
    keyboardType: keyboard,
    decoration: InputDecoration(labelText: label),
    validator:
        validate ??
        (value) => required && (value == null || value.trim().isEmpty)
            ? l.accountRequired
            : null,
  ),
);

class PersonalFields {
  PersonalFields([AccountIdentity? user])
    : name = TextEditingController(text: user?.fullName),
      email = TextEditingController(text: user?.email),
      phone = TextEditingController(text: user?.phone),
      gender = TextEditingController(text: user?.gender),
      city = TextEditingController(text: user?.city),
      birth = TextEditingController(
        text: user == null
            ? null
            : DateFormat('yyyy-MM-dd').format(user.birthDate),
      );

  final TextEditingController name, email, phone, gender, city, birth;

  List<Widget> widgets(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return [
      accountField(name, l.accountFullName, l),
      accountField(
        email,
        l.accountEmail,
        l,
        keyboard: TextInputType.emailAddress,
        validate: (value) =>
            RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(value?.trim() ?? '')
            ? null
            : l.accountEmailRule,
      ),
      accountField(
        phone,
        l.accountMobile,
        l,
        keyboard: TextInputType.phone,
        validate: (value) => phoneError(value, l),
      ),
      accountField(
        birth,
        l.accountBirth,
        l,
        keyboard: TextInputType.datetime,
        validate: (value) {
          try {
            final date = DateFormat('yyyy-MM-dd')
                .parseStrict(value?.trim() ?? '');
            if (date.year >= 1900 && !date.isAfter(DateTime.now())) return null;
          } on FormatException {
            // Show the same hint for malformed or out-of-range dates.
          }
          return l.accountBirth;
        },
      ),
      accountField(gender, l.accountGender, l, required: false),
      accountField(city, l.accountCity, l),
    ];
  }

  Json payload(String language) => {
    'full_name': name.text.trim(),
    'email': email.text.trim(),
    'phone': phone.text.trim(),
    'gender': gender.text.trim().isEmpty ? null : gender.text.trim(),
    'city': city.text.trim(),
    'date_of_birth': birth.text.trim(),
    'preferred_language': language,
  };

  void dispose() {
    for (final controller in [name, email, phone, gender, city, birth]) {
      controller.dispose();
    }
  }
}

const disabilityOptions = [
  'mobility',
  'visual',
  'hearing',
  'neurological',
  'chronic',
  'temporary',
  'other',
  'undisclosed',
];
const aidOptions = [
  'manual_wheelchair',
  'electric_wheelchair',
  'stick',
  'walker',
  'crutches',
  'prosthetic',
  'none',
  'other',
];
const requirementOptions = [
  'step_free',
  'wheelchair_accessible',
  'avoid_stairs',
  'avoid_steep_slopes',
  'avoid_uneven_surfaces',
  'lift_required',
  'resting_points',
  'audio_navigation',
  'visual_navigation',
  'boarding_assistance',
];

String accountOption(String key, AppLocalizations l) => switch (key) {
  'mobility' => l.accountMobilityDisability,
  'visual' => l.accountVisualDisability,
  'hearing' => l.accountHearingDisability,
  'neurological' => l.accountNeurological,
  'chronic' => l.accountChronic,
  'temporary' => l.accountTemporary,
  'other' => l.accountOther,
  'undisclosed' => l.accountUndisclosed,
  'manual_wheelchair' => l.accountManualWheelchair,
  'electric_wheelchair' => l.accountElectricWheelchair,
  'stick' => l.accountStick,
  'walker' => l.accountWalker,
  'crutches' => l.accountCrutches,
  'prosthetic' => l.accountProsthetic,
  'none' => l.accountNoAid,
  'step_free' => l.stepFree,
  'wheelchair_accessible' => l.accountWheelchairAccess,
  'avoid_stairs' => l.accountAvoidStairs,
  'avoid_steep_slopes' => l.avoidSlopes,
  'avoid_uneven_surfaces' => l.accountAvoidUneven,
  'lift_required' => l.accountLiftRequired,
  'resting_points' => l.accountRestingPoints,
  'audio_navigation' => l.accountAudioNavigation,
  'visual_navigation' => l.accountVisualNavigation,
  'boarding_assistance' => l.accountBoardingAssistance,
  _ => l.accountNotProvided,
};

String consentLabel(ConsentField field, AppLocalizations l) => switch (field) {
  ConsentField.bloodGroup => l.medicalBlood,
  ConsentField.conditions => l.accountConditions,
  ConsentField.history => l.medicalHistory,
  ConsentField.medications => l.accountMedications,
  ConsentField.allergies => l.accountAllergies,
  ConsentField.accessibility => l.accessRequirements,
  ConsentField.contacts => l.emergencyContacts,
};

String formatMedicalPacket(Json packet, AppLocalizations l) {
  final fields = packet['fields'] as Json;
  final lines = <String>[packet['full_name'] as String, l.accountSelfReported];
  for (final field in ConsentField.values) {
    final value = fields[field.key];
    if (value == null) continue;
    lines.add('');
    lines.add(consentLabel(field, l));
    if (field == ConsentField.accessibility) {
      lines.addAll(
        (value as List<dynamic>).cast<String>().map(
          (item) => accountOption(item, l),
        ),
      );
    } else if (value is List<dynamic>) {
      for (final entry in value.cast<Json>()) {
        lines.add(
          entry.entries
              .where(
                (item) =>
                    item.value is String && (item.value as String).isNotEmpty,
              )
              .map((item) => item.value as String)
              .join(' · '),
        );
        if (entry['is_primary'] == true) lines.add(l.accountPrimary);
      }
    } else {
      lines.add(value as String);
    }
  }
  return lines.join('\n');
}

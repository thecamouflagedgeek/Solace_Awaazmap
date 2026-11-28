typedef Json = Map<String, dynamic>;

List<T> jsonList<T>(Object? value, T Function(Json) decode) =>
    (value as List<dynamic>? ?? [])
        .map((item) => decode(item as Json))
        .toList();

class AccountIdentity {
  const AccountIdentity(
    this.id,
    this.fullName,
    this.email,
    this.phone,
    this.birthDate,
    this.gender,
    this.city,
    this.language,
    this.onboarded,
    this.onboardingStep,
  );

  factory AccountIdentity.fromJson(Json json) => AccountIdentity(
    json['id'] as int,
    json['full_name'] as String,
    json['email'] as String,
    json['phone'] as String,
    DateTime.parse(json['date_of_birth'] as String),
    json['gender'] as String?,
    json['city'] as String,
    json['preferred_language'] as String,
    json['onboarding_completed'] as bool,
    json['onboarding_step'] as int? ?? 0,
  );

  final int id;
  final String fullName, email, phone, city, language;
  final DateTime birthDate;
  final String? gender;
  final bool onboarded;
  final int onboardingStep;

  String get firstName => fullName.split(RegExp(r'\s+')).first;
  String get initials => fullName
      .split(RegExp(r'\s+'))
      .take(2)
      .map((word) => String.fromCharCode(word.runes.first))
      .join()
      .toUpperCase();

  int ageOn(DateTime today) {
    final beforeBirthday =
        today.month < birthDate.month ||
        (today.month == birthDate.month && today.day < birthDate.day);
    return today.year - birthDate.year - (beforeBirthday ? 1 : 0);
  }
}

class MedicalEntry {
  const MedicalEntry(this.name, this.details);
  factory MedicalEntry.fromJson(Json json, String nameKey) =>
      MedicalEntry(json[nameKey] as String, {
        for (final field in json.entries)
          if (field.key != nameKey) field.key: field.value as String,
      });
  final String name;
  final Map<String, String> details;
  Json toJson(String nameKey) => {nameKey: name, ...details};
}

class AccountMedical {
  const AccountMedical({
    this.bloodGroup,
    this.history = '',
    this.surgeries = '',
    this.instructions = '',
    this.notes = '',
    this.conditions = const [],
    this.medications = const [],
    this.allergies = const [],
  });

  factory AccountMedical.fromJson(Json json) => AccountMedical(
    bloodGroup: json['blood_group'] as String?,
    history: json['medical_history'] as String,
    surgeries: json['previous_surgeries'] as String,
    instructions: json['emergency_instructions'] as String,
    notes: json['additional_notes'] as String,
    conditions: jsonList(
      json['conditions'],
      (item) => MedicalEntry.fromJson(item, 'condition_name'),
    ),
    medications: jsonList(
      json['medications'],
      (item) => MedicalEntry.fromJson(item, 'medication_name'),
    ),
    allergies: jsonList(
      json['allergies'],
      (item) => MedicalEntry.fromJson(item, 'allergen'),
    ),
  );

  final String? bloodGroup;
  final String history, surgeries, instructions, notes;
  final List<MedicalEntry> conditions, medications, allergies;

  Json toJson() => {
    'blood_group': bloodGroup,
    'medical_history': history,
    'previous_surgeries': surgeries,
    'emergency_instructions': instructions,
    'additional_notes': notes,
    'conditions': conditions
        .map((item) => item.toJson('condition_name'))
        .toList(),
    'medications': medications
        .map((item) => item.toJson('medication_name'))
        .toList(),
    'allergies': allergies.map((item) => item.toJson('allergen')).toList(),
  };
}

class AccountAccessibility {
  const AccountAccessibility({
    this.disabilities = const [],
    this.aids = const [],
    this.requirements = const [],
    this.notes = '',
  });

  factory AccountAccessibility.fromJson(Json json) => AccountAccessibility(
    disabilities: (json['disability_categories'] as List<dynamic>)
        .cast<String>(),
    aids: (json['mobility_aids'] as List<dynamic>).cast<String>(),
    requirements: (json['functional_requirements'] as List<dynamic>)
        .cast<String>(),
    notes: json['additional_requirements'] as String,
  );
  final List<String> disabilities, aids, requirements;
  final String notes;
  Json toJson() => {
    'disability_categories': disabilities,
    'mobility_aids': aids,
    'functional_requirements': requirements,
    'additional_requirements': notes,
  };
}

class AccountContact {
  const AccountContact(
    this.id,
    this.name,
    this.relationship,
    this.phone,
    this.primary,
  );
  factory AccountContact.fromJson(Json json) => AccountContact(
    json['id'] as int,
    json['contact_name'] as String,
    json['relationship'] as String,
    json['phone_number'] as String,
    json['is_primary'] as bool,
  );
  final int id;
  final String name, relationship, phone;
  final bool primary;
  Json toJson() => {
    'contact_name': name,
    'relationship': relationship,
    'phone_number': phone,
    'is_primary': primary,
  };
}

enum ConsentField {
  bloodGroup('blood_group'),
  conditions('conditions'),
  history('medical_history'),
  medications('medications'),
  allergies('allergies'),
  accessibility('accessibility_requirements'),
  contacts('emergency_contacts');

  const ConsentField(this.key);
  final String key;
}

class MedicalCard {
  const MedicalCard(
    this.user,
    this.medical,
    this.accessibility,
    this.contacts,
    this.consent,
  );
  factory MedicalCard.fromJson(Json json) => MedicalCard(
    AccountIdentity.fromJson(json['user'] as Json),
    AccountMedical.fromJson(json['medical'] as Json),
    AccountAccessibility.fromJson(json['accessibility'] as Json),
    jsonList(json['contacts'], AccountContact.fromJson),
    {
      for (final field in ConsentField.values)
        field: (json['consent'] as Json)[field.key] == true,
    },
  );
  final AccountIdentity user;
  final AccountMedical medical;
  final AccountAccessibility accessibility;
  final List<AccountContact> contacts;
  final Map<ConsentField, bool> consent;
}

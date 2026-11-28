class MedicalProfile {
  const MedicalProfile({
    this.conditions,
    this.allergies,
    this.medications,
    required this.sharingConsent,
  });

  factory MedicalProfile.fromJson(Map<String, dynamic> json) => MedicalProfile(
    conditions: (json['conditions'] as List<dynamic>?)?.cast<String>(),
    allergies: (json['allergies'] as List<dynamic>?)?.cast<String>(),
    medications: (json['medications'] as List<dynamic>?)?.cast<String>(),
    sharingConsent: json['sharing_consent'] as bool,
  );

  final List<String>? conditions;
  final List<String>? allergies;
  final List<String>? medications;
  final bool sharingConsent;

  Map<String, dynamic> toJson() => {
    'conditions': conditions,
    'allergies': allergies,
    'medications': medications,
    'sharing_consent': sharingConsent,
  };
}

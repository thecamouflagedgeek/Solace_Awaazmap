import 'emergency_contact.dart';
import 'medical_profile.dart';

class FunctionalRequirements {
  const FunctionalRequirements({
    required this.stepFree,
    required this.wheelchairAccessible,
    required this.avoidSteepSlopes,
  });

  factory FunctionalRequirements.fromJson(Map<String, dynamic> json) =>
      FunctionalRequirements(
        stepFree: json['step_free'] as bool,
        wheelchairAccessible: json['wheelchair_accessible'] as bool,
        avoidSteepSlopes: json['avoid_steep_slopes'] as bool,
      );

  final bool stepFree;
  final bool wheelchairAccessible;
  final bool avoidSteepSlopes;

  Map<String, dynamic> toJson() => {
    'step_free': stepFree,
    'wheelchair_accessible': wheelchairAccessible,
    'avoid_steep_slopes': avoidSteepSlopes,
  };
}

class UserProfile {
  const UserProfile({
    this.id,
    required this.name,
    required this.language,
    this.disabilityCategory,
    this.mobilityAid,
    this.requirements,
    this.medical,
    this.contacts,
    required this.journeySharingConsent,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) => UserProfile(
    id: json['id'] as int?,
    name: json['name'] as String,
    language: json['language'] as String,
    disabilityCategory: json['disability_category'] as String?,
    mobilityAid: json['mobility_aid'] as String?,
    requirements: json['requirements'] == null
        ? null
        : FunctionalRequirements.fromJson(
            json['requirements'] as Map<String, dynamic>,
          ),
    medical: json['medical'] == null
        ? null
        : MedicalProfile.fromJson(json['medical'] as Map<String, dynamic>),
    contacts: (json['contacts'] as List<dynamic>?)
        ?.map(
          (value) => EmergencyContact.fromJson(value as Map<String, dynamic>),
        )
        .toList(),
    journeySharingConsent: json['journey_sharing_consent'] as bool,
  );

  final int? id;
  final String name;
  final String language;
  final String? disabilityCategory;
  final String? mobilityAid;
  final FunctionalRequirements? requirements;
  final MedicalProfile? medical;
  final List<EmergencyContact>? contacts;
  final bool journeySharingConsent;

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'language': language,
    'disability_category': disabilityCategory,
    'mobility_aid': mobilityAid,
    'requirements': requirements?.toJson(),
    'medical': medical?.toJson(),
    'contacts': contacts?.map((contact) => contact.toJson()).toList(),
    'journey_sharing_consent': journeySharingConsent,
  };
}

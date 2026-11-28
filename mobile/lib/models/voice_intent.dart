enum IntentType {
  navigate('navigate'),
  routeQuery('route_query'),
  findFacility('find_facility'),
  findTransport('find_transport'),
  repeatInstruction('repeat_instruction'),
  shareJourney('share_journey'),
  emergencySos('emergency_sos'),
  stopNavigation('stop_navigation'),
  medicalId('medical_id'),
  unknown('unknown');

  const IntentType(this.wireValue);
  final String wireValue;

  static IntentType parse(Object? value) =>
      values.where((intent) => intent.wireValue == value).firstOrNull ??
      unknown;
}

class VoiceIntent {
  const VoiceIntent({
    required this.intent,
    this.destination,
    this.facilityCategory,
    this.accessibilityFeature,
    this.clarification,
    this.requirements = const [],
  });

  factory VoiceIntent.fromJson(Map<String, dynamic> json) => VoiceIntent(
    intent: IntentType.parse(json['intent']),
    destination: json['destination'] as String?,
    facilityCategory: json['facility_category'] as String?,
    accessibilityFeature: json['accessibility_feature'] as String?,
    clarification: json['clarification'] as String?,
    requirements:
        (json['requirements'] as List?)?.whereType<String>().toList() ??
        const [],
  );

  final IntentType intent;
  final String? destination,
      facilityCategory,
      accessibilityFeature,
      clarification;
  final List<String> requirements;

  Map<String, dynamic> toJson() => {
    'intent': intent.wireValue,
    'destination': destination,
    'facility_category': facilityCategory,
    'accessibility_feature': accessibilityFeature,
    'clarification': clarification,
    'requirements': requirements,
  };
}

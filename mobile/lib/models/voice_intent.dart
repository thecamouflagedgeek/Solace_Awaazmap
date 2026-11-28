enum IntentType {
  navigate('navigate'),
  routeQuery('route_query'),
  findFacility('find_facility'),
  findTransport('find_transport'),
  repeatInstruction('repeat_instruction'),
  shareJourney('share_journey'),
  emergencySos('emergency_sos'),
  stopNavigation('stop_navigation'),
  unknown('unknown');

  const IntentType(this.wireValue);
  final String wireValue;

  static IntentType parse(Object? value) =>
      values.where((intent) => intent.wireValue == value).firstOrNull ??
      unknown;
}

class VoiceIntent {
  const VoiceIntent({required this.intent, this.destination});

  factory VoiceIntent.fromJson(Map<String, dynamic> json) => VoiceIntent(
    intent: IntentType.parse(json['intent']),
    destination: json['destination'] as String?,
  );

  final IntentType intent;
  final String? destination;

  Map<String, dynamic> toJson() => {
    'intent': intent.wireValue,
    'destination': destination,
  };
}

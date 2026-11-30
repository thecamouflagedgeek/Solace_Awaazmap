enum IntentType {
  navigate('navigate'),
  setOrigin('set_origin'),
  routeQuery('route_query'),
  findFacility('find_facility'),
  findTransport('find_transport'),
  repeatInstruction('repeat_instruction'),
  shareJourney('share_journey'),
  emergencySos('emergency_sos'),
  stopNavigation('stop_navigation'),
  startNavigation('start_navigation'),
  decline('decline'),
  changeRoute('change_route'),
  queryRouteAccessibility('query_route_accessibility'),
  reportDelay('report_delay'),
  pauseNavigation('pause_navigation'),
  resumeNavigation('resume_navigation'),
  getNavigationStatus('get_navigation_status'),
  findAccessibleFacility('find_accessible_facility'),
  getSharingStatus('get_sharing_status'),
  sendCheckIn('send_check_in'),
  requestAssistance('request_assistance'),
  stopJourneySharing('stop_journey_sharing'),
  callContact('call_contact'),
  readJourneyData('read_journey_data'),
  medicalId('medical_id'),
  openPage('open_page'),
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
    this.origin,
    this.destination,
    this.contact,
    this.transit = false,
    this.facilityCategory,
    this.accessibilityFeature,
    this.page,
    this.clarification,
    this.requirements = const [],
  });

  factory VoiceIntent.fromJson(Map<String, dynamic> json) => VoiceIntent(
    intent: IntentType.parse(json['intent']),
    origin: json['origin'] as String?,
    destination: json['destination'] as String?,
    contact: json['contact'] as String?,
    transit: json['transit'] == true,
    facilityCategory: json['facility_category'] as String?,
    accessibilityFeature: json['accessibility_feature'] as String?,
    page: json['page'] as String?,
    clarification: json['clarification'] as String?,
    requirements:
        (json['requirements'] as List?)?.whereType<String>().toList() ??
        const [],
  );

  final IntentType intent;
  final String? origin,
      destination,
      contact,
      facilityCategory,
      accessibilityFeature,
      page,
      clarification;
  final bool transit;
  final List<String> requirements;

  Map<String, dynamic> toJson() => {
    'intent': intent.wireValue,
    'origin': origin,
    'destination': destination,
    'contact': contact,
    'transit': transit,
    'facility_category': facilityCategory,
    'accessibility_feature': accessibilityFeature,
    'page': page,
    'clarification': clarification,
    'requirements': requirements,
  };
}

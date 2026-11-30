import 'package:flutter_test/flutter_test.dart';
import 'package:awaazmap/models/voice_intent.dart';

void main() {
  test('decodes a multilingual route request and entities', () {
    final command = VoiceIntent.fromJson({
      'intent': 'navigate',
      'origin': 'Gurukul station',
      'destination': 'Bandra station',
      'transit': true,
      'requirements': ['wheelchair_accessible', 'avoid_stairs'],
    });

    expect(command.intent, IntentType.navigate);
    expect(command.origin, 'Gurukul station');
    expect(command.destination, 'Bandra station');
    expect(command.transit, isTrue);
    expect(command.requirements, ['wheelchair_accessible', 'avoid_stairs']);
  });

  test('decodes journey-sharing and live-navigation actions', () {
    expect(
      VoiceIntent.fromJson({'intent': 'share_journey', 'contact': 'Mum'})
          .contact,
      'Mum',
    );
    expect(
      VoiceIntent.fromJson({'intent': 'pause_navigation'}).intent,
      IntentType.pauseNavigation,
    );
    expect(
      VoiceIntent.fromJson({'intent': 'stop_journey_sharing'}).intent,
      IntentType.stopJourneySharing,
    );
  });
}

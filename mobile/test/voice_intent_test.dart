import 'package:awaazmap/models/voice_intent.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('voice intents use stable language-independent values', () {
    for (final intent in IntentType.values) {
      expect(
        VoiceIntent.fromJson(VoiceIntent(intent: intent).toJson()).intent,
        intent,
      );
    }
    expect(
      VoiceIntent.fromJson({'intent': 'future_intent'}).intent,
      IntentType.unknown,
    );
  });
}

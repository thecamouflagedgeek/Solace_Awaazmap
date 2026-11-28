import '../models/voice_intent.dart';
import 'api_service.dart';

class IntentService {
  const IntentService(this.api);
  final ApiService api;

  Future<VoiceIntent> interpret(String transcript, String language) async =>
      VoiceIntent.fromJson(
        await api.request<Map<String, dynamic>>(
          'POST',
          '/voice/interpret',
          data: {'transcript': transcript, 'language': language},
        ),
      );
}

import '../models/user_profile.dart';
import 'api_service.dart';

class ProfileService {
  const ProfileService(this.api);
  final ApiService api;

  Future<UserProfile> read(int id) async => UserProfile.fromJson(
    await api.request<Map<String, dynamic>>('GET', '/profiles/$id'),
  );

  Future<UserProfile> save(UserProfile profile) async => UserProfile.fromJson(
    await api.request<Map<String, dynamic>>(
      profile.id == null ? 'POST' : 'PUT',
      profile.id == null ? '/profiles' : '/profiles/${profile.id}',
      data: profile.toJson(),
    ),
  );
}

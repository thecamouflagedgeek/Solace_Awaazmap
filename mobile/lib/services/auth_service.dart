import 'package:flutter/foundation.dart';

import '../config/api_config.dart';

import '../models/account.dart';
import 'api_service.dart';

class AuthService {
  const AuthService(this.api);
  final ApiService api;

  Future<Json> request(String method, String path, [Json? data]) {
    if (kReleaseMode && Uri.parse(ApiConfig.baseUrl).scheme != 'https') {
      throw const ApiException(null);
    }
    return api.request<Json>(method, path, data: data);
  }

  Future<({String token, AccountIdentity user})> authenticate(
    Json data, {
    required bool register,
  }) async {
    final json = await request(
      'POST',
      register ? '/auth/register' : '/auth/login',
      data,
    );
    return (
      token: json['access_token'] as String,
      user: AccountIdentity.fromJson(json['user'] as Json),
    );
  }

  Future<AccountIdentity> identity() async =>
      AccountIdentity.fromJson(await request('GET', '/auth/me'));

  Future<MedicalCard> readCard() async =>
      MedicalCard.fromJson(await request('GET', '/medical-id/me'));
}

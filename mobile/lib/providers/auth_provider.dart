import 'package:flutter/foundation.dart';

import '../models/account.dart';
import '../services/api_service.dart';
import '../services/auth_service.dart';
import '../services/storage_service.dart';

enum AuthState {
  initialising,
  unauthenticated,
  authenticating,
  authenticated,
  onboardingIncomplete,
  expired,
  error,
}

class AuthProvider extends ChangeNotifier {
  AuthProvider(this.service, this.storage);
  final AuthService service;
  final StorageService storage;
  AuthState state = AuthState.initialising;
  String? _token;
  String? get token => _token;
  AccountIdentity? user;
  MedicalCard? card;
  int _generation = 0;

  void _setUser(AccountIdentity identity) {
    if (card?.user.id != identity.id) card = null;
    user = identity;
    state = identity.onboarded
        ? AuthState.authenticated
        : AuthState.onboardingIncomplete;
    notifyListeners();
  }

  Future<void> restore() async {
    state = AuthState.initialising;
    notifyListeners();
    try {
      _token = await storage.readToken();
      if (_token == null) {
        state = AuthState.unauthenticated;
        notifyListeners();
      } else {
        _setUser(await service.identity());
      }
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
        await _clear(AuthState.expired);
      } else {
        state = AuthState.error;
        notifyListeners();
      }
    } on Exception {
      state = AuthState.error;
      notifyListeners();
    }
  }

  Future<void> authenticate(Json fields, {required bool register}) async {
    if (state == AuthState.authenticating) return;
    final previous = state;
    state = AuthState.authenticating;
    notifyListeners();
    try {
      final result = await service.authenticate(fields, register: register);
      await storage.saveToken(result.token);
      _token = result.token;
      card = null;
      ++_generation;
      _setUser(result.user);
    } catch (_) {
      state = user == null ? AuthState.unauthenticated : previous;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> _clear(AuthState next) async {
    ++_generation;
    _token = null;
    user = null;
    card = null;
    state = next;
    notifyListeners();
    try {
      await storage.clearToken();
    } on Exception {
      // The server has already refused or revoked this token.
    }
  }

  Future<void> logout() async {
    try {
      await service.request('POST', '/auth/logout');
    } on ApiException catch (error) {
      if (error.statusCode != 401) rethrow;
    }
    await _clear(AuthState.unauthenticated);
  }

  Future<T> _authenticated<T>(Future<T> Function() work) async {
    final generation = _generation;
    try {
      final value = await work();
      if (generation != _generation) throw const ApiException(401);
      return value;
    } on ApiException catch (error) {
      if (generation == _generation && error.statusCode == 401) {
        await _clear(AuthState.expired);
      }
      rethrow;
    }
  }

  Future<void> loadCard() async {
    final result = await _authenticated(service.readCard);
    card = result;
    _setUser(result.user);
  }

  Future<void> save(String method, String path, [Json? data]) async {
    await _authenticated(() => service.request(method, path, data));
    await loadCard();
  }

  Future<Json> sharePreview() => _authenticated(
    () => service.request('POST', '/medical-id/share-preview'),
  );
}

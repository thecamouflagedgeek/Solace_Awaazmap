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
  int? _voiceConsentAccount;
  bool _voiceConsent = false;
  bool get voiceConsent =>
      token != null && _voiceConsentAccount == user?.id && _voiceConsent;

  Future<void> _setUser(AccountIdentity identity) async {
    if (_voiceConsentAccount != identity.id) {
      final generation = _generation;
      var consent = false;
      try {
        consent = await storage.readVoiceConsent(identity.id);
      } on Exception {
        // Deny cloud access when the local setting cannot be restored.
      }
      if (generation != _generation) return;
      _voiceConsentAccount = identity.id;
      _voiceConsent = consent;
    }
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
        await _setUser(await service.identity());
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
      await _setUser(result.user);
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
    _voiceConsentAccount = null;
    _voiceConsent = false;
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
    await _setUser(result.user);
  }

  Future<void> setVoiceConsent(bool enabled) async {
    final account = user;
    if (account == null || token == null) return;
    final generation = _generation;
    // Persist locally first so the UI responds immediately.
    await storage.saveVoiceConsent(account.id, enabled);
    if (generation != _generation || user?.id != account.id) return;
    _voiceConsentAccount = account.id;
    _voiceConsent = enabled;
    notifyListeners();
    // Sync to the backend so the server can enforce the preference.
    // Uses the dedicated voice-consent endpoint to avoid overwriting medical sharing consent.
    // Errors are non-fatal: local preference is authoritative.
    try {
      await _authenticated(
        () => service.request('PUT', '/consent/me/voice', {
          'voice_processing': enabled,
        }),
      );
    } catch (_) {
      // Local preference is authoritative; backend sync failures are non-fatal.
    }
  }

  Future<void> save(String method, String path, [Json? data]) async {
    await _authenticated(() => service.request(method, path, data));
    // The change is already stored. If refreshing the card fails afterwards (a dropped
    // connection), do not report the save as failed: the person would retry and hit
    // "already exists". The card refreshes next time it is opened.
    try {
      await loadCard();
    } on Object {
      card = null;
      notifyListeners();
    }
  }

  Future<Json> sharePreview() => _authenticated(
    () => service.request('POST', '/medical-id/share-preview'),
  );
}

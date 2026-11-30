import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../config/api_config.dart';
import '../config/app_theme.dart';
import '../providers/auth_provider.dart';
import '../screens/auth_screen.dart';
import '../screens/home_screen.dart';
import '../screens/landing_screen.dart';
import '../screens/onboarding_screen.dart';

class AccountGate extends StatelessWidget {
  const AccountGate({
    super.key,
    this.child,
    this.onboarding = false,
    this.checkBackend = true,
  });
  final Widget? child;
  final bool onboarding, checkBackend;

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    return switch (auth.state) {
      AuthState.initialising => Scaffold(
        backgroundColor: ivory,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                label: 'AwaazMap',
                child: Image.asset(
                  'assets/images/logo.png',
                  width: 112,
                  height: 112,
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(height: 24),
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            ],
          ),
        ),
      ),
      AuthState.error => Scaffold(
        backgroundColor: ivory,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.wifi_off_rounded, size: 52, color: ink),
                    const SizedBox(height: 18),
                    const Text(
                      'Can’t connect to AwaazMap',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 23,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'The app could not restore your session from ${ApiConfig.baseUrl}. Start the backend and make sure this phone and your computer are on the same Wi-Fi. On Android, the address must use your computer’s Wi-Fi IP, not localhost.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: auth.restore,
                      icon: const Icon(Icons.refresh),
                      label: Text(AppLocalizations.of(context)!.retry),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      AuthState.expired => const AuthScreen(expired: true),
      AuthState.authenticating || AuthState.unauthenticated =>
        child == null ? const LandingScreen() : const AuthScreen(),
      AuthState.onboardingIncomplete =>
        onboarding && child != null ? child! : const OnboardingScreen(),
      AuthState.authenticated =>
        child ?? HomeScreen(checkBackend: checkBackend),
    };
  }
}

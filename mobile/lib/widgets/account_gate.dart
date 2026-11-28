import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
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
      AuthState.initialising => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      AuthState.error => Scaffold(
        body: Center(
          child: FilledButton(
            onPressed: auth.restore,
            child: Text(AppLocalizations.of(context)!.retry),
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

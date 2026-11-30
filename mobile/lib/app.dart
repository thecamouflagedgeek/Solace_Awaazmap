import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'config/app_routes.dart';
import 'config/app_theme.dart';
import 'config/constants.dart';
import 'l10n/app_localizations.dart';
import 'providers/app_provider.dart';
import 'providers/auth_provider.dart';
import 'widgets/account_gate.dart';
import 'providers/voice_provider.dart';
import 'providers/journey_provider.dart';
import 'services/journey_service.dart';
import 'services/emergency_service.dart';
import 'services/cloud_voice_service.dart';
import 'services/intent_service.dart';
import 'services/audio_notification_service.dart';
import 'widgets/voice_button.dart';

class AwaazMap extends StatefulWidget {
  const AwaazMap({
    super.key,
    required this.state,
    required this.auth,
    this.checkBackend = true,
  });
  final AppProvider state;
  final AuthProvider auth;
  final bool checkBackend;

  @override
  State<AwaazMap> createState() => _AwaazMapState();
}

class _AwaazMapState extends State<AwaazMap> {
  final _navigator = GlobalKey<NavigatorState>();
  String? _voiceToken;
  bool _hadVoiceConsent = false;

  @override
  void initState() {
    super.initState();
    _voiceToken = widget.auth.token;
    _hadVoiceConsent = widget.auth.voiceConsent;
    widget.auth.addListener(_sessionChanged);
  }

  @override
  void didUpdateWidget(AwaazMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.auth != widget.auth) {
      oldWidget.auth.removeListener(_sessionChanged);
      widget.auth.addListener(_sessionChanged);
    }
  }

  void _sessionChanged() {
    final auth = widget.auth;
    if (_voiceToken != auth.token || (_hadVoiceConsent && !auth.voiceConsent)) {
      final context = _navigator.currentState?.context;
      if (context != null) {
        unawaited(context.read<VoiceProvider>().stop());
        if (_voiceToken != auth.token) context.read<JourneyProvider>().clear();
      }
    }
    _voiceToken = auth.token;
    _hadVoiceConsent = auth.voiceConsent;
    if (widget.auth.state != AuthState.expired) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.auth.state == AuthState.expired) {
        _navigator.currentState?.pushNamedAndRemoveUntil('/auth', (_) => false);
      }
    });
  }

  @override
  void dispose() {
    widget.auth.removeListener(_sessionChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: widget.state),
      ChangeNotifierProvider.value(value: widget.auth),
      ChangeNotifierProvider(
        create: (_) => VoiceProvider(
          cloud: CloudVoiceService(() => widget.auth.token),
          intents: IntentService(widget.state.api),
          savedCloudConsent: () => widget.auth.voiceConsent,
          notifications: AudioNotificationService(
            soundsEnabled: () => widget.state.voiceInteractionSounds,
          ),
        ),
      ),
      Provider(create: (_) => EmergencyService(widget.state.api)),
      ChangeNotifierProvider(
        create: (_) => JourneyProvider(JourneyService(widget.auth.service.api)),
      ),
    ],
    child: Consumer<AppProvider>(
      builder: (context, state, child) => _VoiceLifecycle(
        child: MaterialApp(
          title: 'AwaazMap',
          navigatorKey: _navigator,
          debugShowCheckedModeBanner: false,
          builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
            value: appSystemBars,
            child: child!,
          ),
          theme: appTheme,
          locale: state.locale,
          supportedLocales: supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routes: {
            for (final entry in appRoutes(
              checkBackend: widget.checkBackend,
            ).entries)
              entry.key: switch (entry.key) {
                '/' => (_) => AccountGate(checkBackend: widget.checkBackend),
                '/auth' || '/landing' => entry.value,
                _ => (context) => AccountGate(
                  onboarding: entry.key == '/onboarding',
                  child: entry.value(context),
                ),
              },
          },
          navigatorObservers: [voiceRouteObserver],
        ),
      ),
    ),
  );
}

class _VoiceLifecycle extends StatefulWidget {
  const _VoiceLifecycle({required this.child});
  final Widget child;

  @override
  State<_VoiceLifecycle> createState() => _VoiceLifecycleState();
}

class _VoiceLifecycleState extends State<_VoiceLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      context.read<VoiceProvider>().stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

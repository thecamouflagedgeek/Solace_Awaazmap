import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../providers/app_provider.dart';
import '../widgets/account_forms.dart';

import '../l10n/app_localizations.dart';
import '../widgets/design.dart';
import '../widgets/language_selector.dart';
import '../widgets/voice_consent.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _savingVoice = false;

  Future<void> _changeVoice(bool value) async {
    setState(() => _savingVoice = true);
    final auth = context.read<AuthProvider>();
    final l = AppLocalizations.of(context)!;
    try {
      await auth.setVoiceConsent(value);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(accountError(error, l))));
    } finally {
      if (mounted) setState(() => _savingVoice = false);
    }
  }

  @override
  Widget build(BuildContext context) => DesignPage(
    title: AppLocalizations.of(context)!.settings,
    bottom: const MainTabs(selected: 3),
    children: [
      LanguageSelector(
        persist: (code) => context.read<AuthProvider>().save(
          'PUT',
          '/profiles/me/language',
          {'preferred_language': code},
        ),
      ),
      Surface(
        child: VoiceConsentTile(
          enabled: context.select((AuthProvider auth) => auth.voiceConsent),
          onChanged: _savingVoice ? null : _changeVoice,
        ),
      ),
      Surface(
        child: SwitchListTile(
          title: Text(AppLocalizations.of(context)!.voiceInteractionSounds),
          subtitle: Text(AppLocalizations.of(context)!.voiceInteractionSoundsDesc),
          value: context.select((AppProvider app) => app.voiceInteractionSounds),
          onChanged: (value) => context.read<AppProvider>().setVoiceInteractionSounds(value),
        ),
      ),
      OutlinedButton.icon(
        icon: const Icon(Icons.logout),
        label: Text(AppLocalizations.of(context)!.accountLogout),
        onPressed: () async {
          final auth = context.read<AuthProvider>();
          final l = AppLocalizations.of(context)!;
          try {
            await auth.logout();
            if (context.mounted) {
              Navigator.pushNamedAndRemoveUntil(context, '/auth', (_) => false);
            }
          } catch (failure) {
            if (context.mounted) {
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(SnackBar(content: Text(accountError(failure, l))));
            }
          }
        },
      ),
      FeatureLink(
        Icons.accessible_forward,
        AppLocalizations.of(context)!.introduction,
        '/landing',
      ),
    ],
  );
}

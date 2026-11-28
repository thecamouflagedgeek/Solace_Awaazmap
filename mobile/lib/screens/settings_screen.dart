import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../widgets/account_forms.dart';

import '../l10n/app_localizations.dart';
import '../widgets/design.dart';
import '../widgets/language_selector.dart';
import '../widgets/voice_button.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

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
      Surface(child: VoiceButton()),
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

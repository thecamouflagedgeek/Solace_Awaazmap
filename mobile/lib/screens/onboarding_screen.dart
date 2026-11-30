import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/account_editors.dart';
import '../widgets/account_forms.dart';
import '../widgets/design.dart';
import '../widgets/language_selector.dart';
import '../widgets/voice_consent.dart';
import 'emergency_contacts_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late int step;
  bool busy = false;
  late bool voiceConsent;
  String? error;

  @override
  void initState() {
    super.initState();
    step = context.read<AuthProvider>().user!.onboardingStep;
    voiceConsent = context.read<AuthProvider>().voiceConsent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    final auth = context.read<AuthProvider>();
    final l = AppLocalizations.of(context)!;
    try {
      await auth.loadCard();
      if (mounted) setState(() => error = null);
    } catch (failure) {
      if (mounted) setState(() => error = accountError(failure, l));
    }
  }

  Future<void> next() async {
    final auth = context.read<AuthProvider>();
    final app = context.read<AppProvider>();
    final l = AppLocalizations.of(context)!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      if (step == 0 && auth.user!.language != app.locale.languageCode) {
        final fields = PersonalFields(auth.user);
        final payload = fields.payload(app.locale.languageCode);
        fields.dispose();
        await auth.save('PUT', '/profiles/me', payload);
      }
      if (step == 2) await auth.setVoiceConsent(voiceConsent);
      await auth.save(
        'POST',
        step == 2
            ? '/profiles/me/onboarding/complete'
            : '/profiles/me/onboarding/progress/${step + 1}',
      );
      if (!mounted) return;
      if (step == 2) {
        Navigator.pushNamedAndRemoveUntil(context, '/home', (_) => false);
      } else {
        setState(() => step++);
      }
    } catch (failure) {
      if (mounted) setState(() => error = accountError(failure, l));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final ready = context.watch<AuthProvider>().card != null;
    return DesignPage(
      showHome: false,
      title: l.setupApp,
      showSos: false,
      children: [
        LinearProgressIndicator(
          value: (step + 1) / 3,
          semanticsLabel: l.setupStep(step + 1),
        ),
        Text(
          [l.chooseLanguage, l.medicalHistory, l.accessPreferences][step],
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        if (error != null) ...[
          Text(error!),
          if (!ready) TextButton(onPressed: load, child: Text(l.retry)),
        ],
        if (step == 0) ...[
          const LanguageSelector(),
          _entry(
            l.accountEditProfile,
            Icons.badge_outlined,
            AccountSection.personal,
            ready,
          ),
        ],
        if (step == 1) ...[
          Text(l.accountOptionalMedical),
          _entry(
            l.medicalHistory,
            Icons.medical_services_outlined,
            AccountSection.medical,
            ready,
          ),
          _entry(
            l.medicationsAllergies,
            Icons.medication_outlined,
            AccountSection.medications,
            ready,
          ),
        ],
        if (step == 2) ...[
          Surface(
            child: VoiceConsentTile(
              enabled: voiceConsent,
              onChanged: busy
                  ? null
                  : (value) => setState(() => voiceConsent = value),
            ),
          ),
          _entry(
            l.accessRequirements,
            Icons.accessible_forward,
            AccountSection.accessibility,
            ready,
          ),
          Surface(
            padding: EdgeInsets.zero,
            child: ListTile(
              enabled: ready,
              leading: const Icon(Icons.contacts_outlined),
              title: Text(l.emergencyContacts),
              onTap: ready
                  ? () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const EmergencyContactsScreen(),
                      ),
                    )
                  : null,
            ),
          ),
        ],
        FilledButton(
          onPressed: busy || !ready ? null : next,
          child: Text(
            step == 2
                ? l.openHome
                : step == 1
                ? l.accountContinueOptional
                : l.continueSetup,
          ),
        ),
        if (step > 0)
          TextButton(
            onPressed: busy ? null : () => setState(() => step--),
            child: Text(l.previousStep),
          ),
        if (busy || (!ready && error == null)) const LinearProgressIndicator(),
      ],
    );
  }

  Widget _entry(
    String title,
    IconData icon,
    AccountSection section,
    bool ready,
  ) => Surface(
    padding: EdgeInsets.zero,
    child: ListTile(
      enabled: ready,
      title: Text(title),
      leading: Icon(icon),
      trailing: const Icon(Icons.chevron_right),
      onTap: ready ? () => openAccountEditor(context, section) : null,
    ),
  );
}

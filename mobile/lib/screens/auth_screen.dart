import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/account_forms.dart';
import '../widgets/design.dart';
import '../widgets/language_selector.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key, this.expired = false});
  final bool expired;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final form = GlobalKey<FormState>();
  final identifier = TextEditingController();
  final password = TextEditingController();
  final confirmation = TextEditingController();
  final personal = PersonalFields();
  late bool register;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_modeInitialised) {
      register = ModalRoute.of(context)?.settings.arguments == true;
      _modeInitialised = true;
    }
  }

  bool _modeInitialised = false;
  bool obscure = true;
  bool obscureConfirmation = true;
  String? error;

  @override
  void dispose() {
    for (final controller in [identifier, password, confirmation]) {
      controller.dispose();
    }
    personal.dispose();
    super.dispose();
  }

  Future<void> submit() async {
    if (!form.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    if (auth.state == AuthState.authenticating) return;
    final app = context.read<AppProvider>();
    final l = AppLocalizations.of(context)!;
    final Json fields = register
        ? {
            ...personal.payload(app.locale.languageCode),
            'password': password.text,
          }
        : {'identifier': identifier.text.trim(), 'password': password.text};
    setState(() => error = null);
    try {
      await auth.authenticate(fields, register: register);
      if (!mounted) return;
      await applyAccountLanguage(app, auth.user!.language);
      if (!mounted) return;
      Navigator.pushNamedAndRemoveUntil(
        context,
        auth.user!.onboarded ? '/home' : '/onboarding',
        (_) => false,
      );
    } catch (failure) {
      if (mounted) {
        setState(() => error = accountError(failure, l, login: !register));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final busy =
        context.watch<AuthProvider>().state == AuthState.authenticating;
    return DesignPage(
      showHome: false,
      title: l.welcomeApp,
      showSos: false,
      children: [
        const Center(child: IconTile(Icons.accessible_forward, size: 70)),
        Surface(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  register ? l.accountRegister : l.accountLogin,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 23,
                  ),
                ),
                const SizedBox(height: 12),
                if (widget.expired ||
                    context.watch<AuthProvider>().state == AuthState.expired)
                  Text(l.accountExpired),
                if (register)
                  ...personal.widgets(context)
                else
                  accountField(
                    identifier,
                    l.phoneEmail,
                    l,
                    keyboard: TextInputType.emailAddress,
                  ),
                TextFormField(
                  controller: password,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: l.accountPassword,
                    suffixIcon: IconButton(
                      tooltip: obscure
                          ? l.accountShowPassword
                          : l.accountHidePassword,
                      onPressed: () => setState(() => obscure = !obscure),
                      icon: Icon(
                        obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return l.accountRequired;
                    }
                    if (register &&
                        (value.length < 12 ||
                            value.length > 128 ||
                            !RegExp(r'[0-9]').hasMatch(value) ||
                            !value.runes.any((code) {
                              final character = String.fromCharCode(code);
                              return character.toUpperCase() !=
                                  character.toLowerCase();
                            }))) {
                      return l.accountPasswordRule;
                    }
                    return null;
                  },
                ),
                if (register) ...[
                  const SizedBox(height: 8),
                  TextFormField(
                    controller: confirmation,
                    obscureText: obscureConfirmation,
                    decoration: InputDecoration(
                      labelText: l.accountConfirmPassword,
                      suffixIcon: IconButton(
                        tooltip: obscureConfirmation
                            ? l.accountShowPassword
                            : l.accountHidePassword,
                        onPressed: () => setState(
                          () => obscureConfirmation = !obscureConfirmation,
                        ),
                        icon: Icon(
                          obscureConfirmation
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                      ),
                    ),
                    validator: (value) => value == password.text
                        ? null
                        : l.accountPasswordsDiffer,
                  ),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Semantics(liveRegion: true, child: Text(error!)),
                  ),
              ],
            ),
          ),
        ),
        const LanguageSelector(),
        FilledButton(
          onPressed: busy ? null : submit,
          child: Text(register ? l.accountRegister : l.accountLogin),
        ),
        if (busy) const LinearProgressIndicator(),
        TextButton(
          onPressed: busy
              ? null
              : () => setState(() {
                  register = !register;
                  error = null;
                  password.clear();
                  confirmation.clear();
                }),
          child: Text(register ? l.loginPrompt : l.accountRegister),
        ),
      ],
    );
  }
}

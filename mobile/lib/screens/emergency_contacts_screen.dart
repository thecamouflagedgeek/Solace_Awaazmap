import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../widgets/account_editors.dart';
import '../widgets/account_forms.dart';
import '../widgets/design.dart';

class EmergencyContactsScreen extends StatefulWidget {
  const EmergencyContactsScreen({super.key});

  @override
  State<EmergencyContactsScreen> createState() =>
      _EmergencyContactsScreenState();
}

class _EmergencyContactsScreenState extends State<EmergencyContactsScreen> {
  String? error;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.read<AuthProvider>().card == null) load();
    });
  }

  Future<void> load() => run((auth) => auth.loadCard());

  Future<void> run(Future<void> Function(AuthProvider) work) async {
    if (busy) return;
    final auth = context.read<AuthProvider>();
    final l = AppLocalizations.of(context)!;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work(auth);
    } catch (failure) {
      if (mounted) setState(() => error = accountError(failure, l));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> remove(AccountContact contact) async {
    final l = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.accountDeleteContact),
        content: Text(contact.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(l.accountDelete),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await run((auth) => auth.save('DELETE', '/contacts/${contact.id}'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final auth = context.watch<AuthProvider>();
    final card = auth.card;
    return DesignPage(
      title: l.emergencyContacts,
      showSos: false,
      children: [
        if (busy) const LinearProgressIndicator(),
        if (error != null) Text(error!),
        if (card == null)
          // The saved list could not be loaded (no connection, or the login expired). Adding a
          // contact does not need it, so the Add button stays available next to Retry.
          TextButton(
            onPressed: busy || auth.user == null ? null : load,
            child: Text(l.retry),
          ),
        if (card == null && auth.user != null) addButton(l),
        if (card != null) ...[
          if (card.contacts.isEmpty) Surface(child: Text(l.accountNoContacts)),
          for (final contact in card.contacts)
            Surface(
              padding: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(
                  contact.primary ? Icons.star_outline : Icons.person_outline,
                ),
                title: Text(contact.name),
                subtitle: Text(
                  [
                    contact.relationship,
                    contact.phone,
                    if (contact.primary) l.accountPrimary,
                  ].join(' · '),
                ),
                onTap: busy
                    ? null
                    : () => openAccountEditor(
                        context,
                        AccountSection.contact,
                        contact: contact,
                      ),
                trailing: IconButton(
                  tooltip: l.accountDelete,
                  icon: const Icon(Icons.delete_outline),
                  onPressed: busy ? null : () => remove(contact),
                ),
              ),
            ),
          addButton(l),
        ],
      ],
    );
  }

  Widget addButton(AppLocalizations l) => FilledButton.icon(
    onPressed: busy
        ? null
        : () => openAccountEditor(context, AccountSection.contact),
    icon: const Icon(Icons.add),
    label: Text(l.accountAddContact),
  );
}

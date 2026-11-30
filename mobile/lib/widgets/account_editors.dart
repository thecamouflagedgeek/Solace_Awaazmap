import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../services/api_service.dart';
import 'account_forms.dart';
import 'country_phone_field.dart';
import 'design.dart';

enum AccountSection {
  personal,
  medical,
  medications,
  accessibility,
  consent,
  contact,
}

Future<bool?> openAccountEditor(
  BuildContext context,
  AccountSection section, {
  AccountContact? contact,
}) => Navigator.of(context).push<bool>(
  MaterialPageRoute(builder: (_) => _AccountEditor(section, contact)),
);

class _AccountEditor extends StatefulWidget {
  const _AccountEditor(this.section, this.contact);
  final AccountSection section;
  final AccountContact? contact;

  @override
  State<_AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends State<_AccountEditor> {
  final form = GlobalKey<FormState>();
  late final PersonalFields personal;
  final inputs = <String, TextEditingController>{};
  late final AccountMedical medical;
  late final List<MedicalEntry> conditions, medications, allergies;
  late final Set<String> disabilities, aids, requirements;
  late final Map<ConsentField, bool> consent;
  String? blood;
  late bool primary;
  bool busy = false;
  String? error;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    final card = auth.card;
    medical = card?.medical ?? const AccountMedical();
    personal = PersonalFields(auth.user);
    conditions = [...medical.conditions];
    medications = [...medical.medications];
    allergies = [...medical.allergies];
    final accessibility = card?.accessibility ?? const AccountAccessibility();
    disabilities = accessibility.disabilities.toSet();
    aids = accessibility.aids.toSet();
    requirements = accessibility.requirements.toSet();
    consent = {...?card?.consent};
    blood = medical.bloodGroup;
    primary = widget.contact?.primary ?? false;
    final defaults = {
      'history': medical.history,
      'surgeries': medical.surgeries,
      'instructions': medical.instructions,
      'notes': medical.notes,
      'requirements': accessibility.notes,
      'name': widget.contact?.name ?? '',
      'relationship': widget.contact?.relationship ?? '',
      'phone': widget.contact?.phone ?? '',
    };
    for (final entry in defaults.entries) {
      inputs[entry.key] = TextEditingController(text: entry.value);
    }
  }

  @override
  void dispose() {
    personal.dispose();
    for (final controller in inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  String value(String key) => inputs[key]!.text.trim();

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    final auth = context.read<AuthProvider>();
    final l = AppLocalizations.of(context)!;
    final language = context.read<AppProvider>().locale.languageCode;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      switch (widget.section) {
        case AccountSection.personal:
          await auth.save('PUT', '/profiles/me', personal.payload(language));
        case AccountSection.medical:
        case AccountSection.medications:
          await auth.save(
            'PUT',
            '/profiles/me/medical',
            AccountMedical(
              bloodGroup: blood,
              history: value('history'),
              surgeries: value('surgeries'),
              instructions: value('instructions'),
              notes: value('notes'),
              conditions: conditions,
              medications: medications,
              allergies: allergies,
            ).toJson(),
          );
        case AccountSection.accessibility:
          await auth.save(
            'PUT',
            '/profiles/me/accessibility',
            AccountAccessibility(
              disabilities: disabilities.toList(),
              aids: aids.toList(),
              requirements: requirements.toList(),
              notes: value('requirements'),
            ).toJson(),
          );
        case AccountSection.consent:
          await auth.save('PUT', '/consent/me', {
            for (final field in ConsentField.values)
              field.key: consent[field] ?? false,
          });
        case AccountSection.contact:
          final id = widget.contact?.id;
          await auth.save(
            id == null ? 'POST' : 'PUT',
            id == null ? '/contacts' : '/contacts/$id',
            AccountContact(
              id ?? 0,
              value('name'),
              value('relationship'),
              value('phone'),
              primary,
            ).toJson(),
          );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted) {
        setState(() {
          busy = false;
          error =
              widget.section == AccountSection.contact &&
                  failure is ApiException &&
                  failure.statusCode == 409
              ? l.accountContactDuplicate
              : accountError(failure, l);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final active = context.watch<AuthProvider>().user != null;
    final title = switch (widget.section) {
      AccountSection.personal => l.accountEditProfile,
      AccountSection.medical => l.medicalHistory,
      AccountSection.medications => l.medicationsAllergies,
      AccountSection.accessibility => l.accessRequirements,
      AccountSection.consent => l.privacyConsent,
      AccountSection.contact => l.accountEditContact,
    };
    if (!active) {
      return DesignPage(
        title: title,
        showSos: false,
        children: [Text(l.accountExpired)],
      );
    }
    return Form(
      key: form,
      child: DesignPage(
        title: title,
        showSos: false,
        children: [
          Surface(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...switch (widget.section) {
                  AccountSection.personal => personal.widgets(context),
                  AccountSection.medical => [
                    DropdownButtonFormField<String?>(
                      initialValue: blood,
                      decoration: InputDecoration(labelText: l.medicalBlood),
                      items: [
                        DropdownMenuItem(
                          value: null,
                          child: Text(l.accountNotProvided),
                        ),
                        for (final item in [
                          'A+',
                          'A-',
                          'B+',
                          'B-',
                          'AB+',
                          'AB-',
                          'O+',
                          'O-',
                        ])
                          DropdownMenuItem(value: item, child: Text(item)),
                      ],
                      onChanged: (item) => setState(() => blood = item),
                    ),
                    const SizedBox(height: 12),
                    noteField('history', l.medicalHistory, l),
                    noteField('surgeries', l.accountSurgeries, l),
                    noteField(
                      'instructions',
                      l.accountEmergencyInstructions,
                      l,
                    ),
                    noteField('notes', l.accountNotes, l),
                    entrySection(l.accountConditions, conditions, {
                      'notes': l.accountNotes,
                    }, l),
                  ],
                  AccountSection.medications => [
                    entrySection(l.accountMedications, medications, {
                      'dosage': l.accountDosage,
                      'frequency': l.accountFrequency,
                      'notes': l.accountNotes,
                    }, l),
                    entrySection(l.accountAllergies, allergies, {
                      'reaction': l.accountReaction,
                      'notes': l.accountNotes,
                    }, l),
                  ],
                  AccountSection.accessibility => [
                    choices(
                      l.accountDisability,
                      disabilityOptions,
                      disabilities,
                      l,
                    ),
                    choices(l.medicalMobility, aidOptions, aids, l),
                    choices(
                      l.accessRequirements,
                      requirementOptions,
                      requirements,
                      l,
                    ),
                    noteField('requirements', l.accountNotes, l),
                  ],
                  AccountSection.consent => [
                    Text(l.accountConsentExplanation),
                    for (final field in ConsentField.values)
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(consentLabel(field, l)),
                        value: consent[field] ?? false,
                        onChanged: (value) =>
                            setState(() => consent[field] = value),
                      ),
                  ],
                  AccountSection.contact => [
                    accountField(inputs['name']!, l.accountFullName, l),
                    accountField(
                      inputs['relationship']!,
                      l.accountRelationship,
                      l,
                    ),
                    CountryPhoneField(
                      controller: inputs['phone']!,
                      label: l.accountMobile,
                      validate: (value) => phoneError(value, l),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(l.accountPrimary),
                      value: primary,
                      onChanged: (value) => setState(() => primary = value),
                    ),
                  ],
                },
              ],
            ),
          ),
          // Right above the button: a message at the top of the page is out of sight once the
          // keyboard is open or the form is scrolled.
          if (error != null)
            Semantics(
              liveRegion: true,
              child: Container(
                key: const Key('editor-error'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFFDECEA),
                  border: Border.all(color: const Color(0xFFB3261E), width: 2),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.error_outline, color: Color(0xFFB3261E)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        error!,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          FilledButton(
            onPressed: busy ? null : save,
            child: Text(l.accountSave),
          ),
          if (busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }

  Widget noteField(String key, String title, AppLocalizations l) =>
      accountField(inputs[key]!, title, l, required: false, lines: 2);

  Widget choices(
    String title,
    List<String> options,
    Set<String> selected,
    AppLocalizations l,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 5),
      Wrap(
        spacing: 6,
        children: [
          for (final key in options)
            FilterChip(
              label: Text(accountOption(key, l)),
              selected: selected.contains(key),
              onSelected: (value) => setState(() {
                if (!value) {
                  selected.remove(key);
                } else {
                  if (key == 'none' || key == 'undisclosed') {
                    selected.clear();
                  } else {
                    selected.removeAll(['none', 'undisclosed']);
                  }
                  selected.add(key);
                }
              }),
            ),
        ],
      ),
      const SizedBox(height: 12),
    ],
  );

  Widget entrySection(
    String title,
    List<MedicalEntry> list,
    Map<String, String> details,
    AppLocalizations l,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      for (final (index, entry) in list.indexed)
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(entry.name),
          onTap: () => editEntry(title, list, details, l, index),
          trailing: IconButton(
            tooltip: l.accountDelete,
            onPressed: () => setState(() => list.removeAt(index)),
            icon: const Icon(Icons.delete_outline),
          ),
        ),
      TextButton.icon(
        onPressed: () => editEntry(title, list, details, l),
        icon: const Icon(Icons.add),
        label: Text(l.accountAdd),
      ),
    ],
  );

  Future<void> editEntry(
    String title,
    List<MedicalEntry> entries,
    Map<String, String> details,
    AppLocalizations l, [
    int? index,
  ]) async {
    final entry = await showDialog<MedicalEntry>(
      context: context,
      builder: (_) => _MedicalEntryDialog(
        title: title,
        details: details,
        initial: index == null ? null : entries[index],
      ),
    );
    if (!mounted || entry == null) return;
    setState(() {
      if (index == null) {
        entries.add(entry);
      } else {
        entries[index] = entry;
      }
    });
  }
}

class _MedicalEntryDialog extends StatefulWidget {
  const _MedicalEntryDialog({
    required this.title,
    required this.details,
    this.initial,
  });
  final String title;
  final Map<String, String> details;
  final MedicalEntry? initial;

  @override
  State<_MedicalEntryDialog> createState() => _MedicalEntryDialogState();
}

class _MedicalEntryDialogState extends State<_MedicalEntryDialog> {
  final form = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.initial?.name);
  late final details = {
    for (final key in widget.details.keys)
      key: TextEditingController(text: widget.initial?.details[key]),
  };

  @override
  void dispose() {
    name.dispose();
    for (final controller in details.values) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Form(
          key: form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              accountField(name, l.accountEntryName, l),
              for (final field in details.entries)
                accountField(
                  field.value,
                  widget.details[field.key]!,
                  l,
                  required: false,
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () {
            if (form.currentState!.validate()) {
              Navigator.pop(
                context,
                MedicalEntry(name.text.trim(), {
                  for (final field in details.entries)
                    field.key: field.value.text.trim(),
                }),
              );
            }
          },
          child: Text(l.accountSave),
        ),
      ],
    );
  }
}

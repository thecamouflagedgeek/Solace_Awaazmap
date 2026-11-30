import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../models/account.dart';
import '../providers/auth_provider.dart';
import '../widgets/design.dart';

class RescuePacketScreen extends StatelessWidget {
  const RescuePacketScreen({super.key});

  @override
  Widget build(BuildContext context) => DesignPage(
    title: AppLocalizations.of(context)!.rescueInfo,
    children: const [Surface(child: RescuePacket())],
  );
}

class RescuePacket extends StatefulWidget {
  const RescuePacket({super.key});

  @override
  State<RescuePacket> createState() => _RescuePacketState();
}

class _RescuePacketState extends State<RescuePacket> {
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && context.read<AuthProvider>().card == null) _load();
    });
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      await context.read<AuthProvider>().loadCard();
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final l = AppLocalizations.of(context)!;
    final card = auth.card;
    final contacts = [
      for (final contact in card?.contacts ?? const <AccountContact>[])
        if (contact.primary) contact,
      for (final contact in card?.contacts ?? const <AccountContact>[])
        if (!contact.primary) contact,
    ];
    final medical = card?.medical;
    final sections = {
      l.medicalBlood: medical?.bloodGroup ?? '',
      l.accountAllergies: _entries(medical?.allergies),
      l.accountConditions: _entries(medical?.conditions),
      l.accountMedications: _entries(medical?.medications),
      l.accountEmergencyInstructions: medical?.instructions ?? '',
      l.medicalHistory: medical?.history ?? '',
      l.accessRequirements: [
        ...?card?.accessibility.aids,
        ...?card?.accessibility.requirements,
        if (card?.accessibility.notes.isNotEmpty == true)
          card!.accessibility.notes,
      ].join(', '),
    };
    final heading = Theme.of(context).textTheme.titleMedium;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l.emergencyContacts, style: heading),
        for (final contact in contacts)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(contact.primary ? Icons.star : Icons.person_outline),
            title: Text(contact.name),
            subtitle: Text('${contact.relationship}\n${contact.phone}'),
          ),
        if (card != null && contacts.isEmpty) Text(l.sosNoContacts),
        const Divider(),
        Text(auth.user?.fullName ?? '', style: heading),
        if (card == null)
          if (_failed) ...[
            Text(l.sosPacketUnavailable),
            TextButton(onPressed: _load, child: Text(l.retry)),
          ] else
            const LinearProgressIndicator()
        else if (sections.values.every((value) => value.trim().isEmpty))
          Text(l.sosNoMedical)
        else
          for (final section in sections.entries)
            if (section.value.trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(section.key, style: heading),
                    Text(section.value),
                  ],
                ),
              ),
      ],
    );
  }

  String _entries(List<MedicalEntry>? items) => (items ?? [])
      .map(
        (item) => [
          item.name,
          ...item.details.values.where((value) => value.trim().isNotEmpty),
        ].join(' · '),
      )
      .join('\n');
}

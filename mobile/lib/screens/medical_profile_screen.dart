import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../providers/voice_provider.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../models/account.dart';
import '../models/voice_intent.dart';
import '../widgets/account_editors.dart';
import '../widgets/account_forms.dart';
import '../widgets/design.dart';
import '../widgets/awaaz_voice_fab.dart';

const _background = Color(0xfffaf5ed);

class MedicalProfileScreen extends StatefulWidget {
  const MedicalProfileScreen({super.key});

  @override
  State<MedicalProfileScreen> createState() => _MedicalProfileScreenState();
}

class _MedicalProfileScreenState extends State<MedicalProfileScreen> {
  String? error;
  bool sharing = false;
  bool fetchingPacket = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> load() async {
    final auth = context.read<AuthProvider>();
    final l = AppLocalizations.of(context)!;
    setState(() => error = null);
    try {
      await auth.loadCard();
    } catch (failure) {
      if (mounted) setState(() => error = accountError(failure, l));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final card = context.watch<AuthProvider>().card;
    return Scaffold(
      floatingActionButton: AwaazVoiceFab(onCommand: _handleVoiceCommand),
      backgroundColor: _background,
      appBar: AppBar(
        backgroundColor: _background,
        centerTitle: false,
        toolbarHeight:
            70 +
            (MediaQuery.textScalerOf(context).scale(20) - 20).clamp(0.0, 46.0),
        titleSpacing: 0,
        title: Row(
          children: [
            const IconTile(Icons.badge_outlined, size: 37),
            const SizedBox(width: 11),
            Flexible(child: Text(strings.medicalId, maxLines: 2)),
          ],
        ),
        actions: [
          const HomeButton(),
          Padding(
            padding: const EdgeInsets.only(right: 13),
            child: TextButton.icon(
              onPressed: () {
                context.read<VoiceProvider>().stop();
                Navigator.pushNamed(context, '/sos');
              },
              style: TextButton.styleFrom(
                minimumSize: const Size(48, 48),
                foregroundColor: ink,
                backgroundColor: const Color(0xffffefeb),
                side: const BorderSide(color: Color(0xffffcbc4)),
                padding: const EdgeInsets.symmetric(horizontal: 12),
              ),
              icon: const Icon(Icons.emergency_outlined, color: emergencyRed),
              label: Text(
                'SOS',
                semanticsLabel: strings.sos,
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const IgnorePointer(child: CustomPaint(painter: _GoldWave())),
          Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 580),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(13, 13, 13, 28),
                children: [
                  if (card == null) ...[
                    if (error == null) const LinearProgressIndicator(),
                    if (error != null) ...[
                      Text(error!),
                      TextButton(onPressed: load, child: Text(strings.retry)),
                    ],
                  ] else ...[
                    _IdentityCard(
                      card: card,
                      onDetails: () => _details(context, strings),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 6, left: 4),
                      child: Text(strings.accountSelfReported),
                    ),
                    if (error != null) Text(error!),
                    const SizedBox(height: 18),
                    Builder(
                      builder: (buttonContext) => _ShareTile(
                        onTap: () => _share(buttonContext, strings),
                      ),
                    ),
                    if (fetchingPacket) const LinearProgressIndicator(),
                    const SizedBox(height: 24),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _Shortcut(
                              icon: Icons.medical_services_outlined,
                              title: strings.medicalHistory,
                              onTap: () => openAccountEditor(
                                context,
                                AccountSection.medical,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _Shortcut(
                              icon: Icons.medication_outlined,
                              title: strings.medicalShortcutMedication,
                              onTap: () => openAccountEditor(
                                context,
                                AccountSection.medications,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _Shortcut(
                              icon: Icons.people_alt,
                              title: strings.emergencyContacts,
                              onTap: () =>
                                  Navigator.pushNamed(context, '/contacts'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _details(BuildContext context, AppLocalizations strings) async {
    final section = await showModalBottomSheet<AccountSection>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          children: [
            for (final option in [
              (AccountSection.personal, strings.accountEditProfile),
              (AccountSection.accessibility, strings.accessRequirements),
              (AccountSection.consent, strings.privacyConsent),
            ])
              ListTile(
                title: Text(option.$2),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(sheet, option.$1),
              ),
            ExpansionTile(
              title: Text(strings.abhaLink),
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(strings.accountAbhaUnavailable),
                ),
              ],
            ),
          ],
        ),
      ),
    );
    if (context.mounted && section != null) {
      await openAccountEditor(context, section);
    }
  }

  Future<void> _handleVoiceCommand(
    VoiceIntent command,
    String transcript,
  ) async {
    final query = transcript.toLowerCase();
    final auth = context.read<AuthProvider>();
    final voice = context.read<VoiceProvider>();
    final language = context.read<AppProvider>().locale.toLanguageTag();
    if (query.contains('share') ||
        query.contains('send medical') ||
        query.contains('शेयर') ||
        query.contains('साझा')) {
      // The existing share workflow presents the authorised packet and asks the
      // user to confirm before opening the system share sheet.
      await _share(context, AppLocalizations.of(context)!);
      if (mounted) {
        await voice.speak(
          'Medical ID sharing uses a confirmation and the system share sheet. Information is only sent if you choose a recipient and confirm there.',
          language,
        );
      }
      return;
    }
    if (query.contains('update') ||
        query.contains('edit') ||
        query.contains('change') ||
        query.contains('अपडेट') ||
        query.contains('बदल')) {
      final section =
          query.contains('access') ||
              query.contains('wheelchair') ||
              query.contains('accessibility') ||
              query.contains('सुलभता')
          ? AccountSection.accessibility
          : query.contains('medication') ||
                query.contains('allerg') ||
                query.contains('condition') ||
                query.contains('medicine') ||
                query.contains('दवा')
          ? AccountSection.medical
          : AccountSection.personal;
      final saved = await openAccountEditor(context, section);
      if (saved == true && mounted) {
        await voice.speak('Your profile changes were saved.', language);
      }
      return;
    }
    if (auth.card == null) {
      try {
        await load();
      } catch (_) {}
    }
    if (!mounted) return;
    final card = context.read<AuthProvider>().card;
    if (card == null) {
      await voice.speak(
        'Medical information is not available. Please check your connection and try again.',
        language,
      );
      return;
    }
    final medical = card.medical;
    final parts = <String>[
      'Medical ID for ${card.user.fullName}.',
      if (card.user.ageOn(DateTime.now()) >= 0)
        'Age ${card.user.ageOn(DateTime.now())}.',
      if (card.user.city.isNotEmpty) 'City ${card.user.city}.',
      if (medical.bloodGroup?.isNotEmpty == true)
        'Blood group ${medical.bloodGroup}.',
      if (medical.conditions.isNotEmpty)
        'Conditions: ${medical.conditions.map((entry) => entry.name).join(', ')}.',
      if (medical.allergies.isNotEmpty)
        'Allergies: ${medical.allergies.map((entry) => entry.name).join(', ')}.',
      if (medical.medications.isNotEmpty)
        'Medications: ${medical.medications.map((entry) => entry.name).join(', ')}.',
      if (medical.history.trim().isNotEmpty)
        'Medical history: ${medical.history.trim()}.',
      if (medical.instructions.trim().isNotEmpty)
        'Emergency instructions: ${medical.instructions.trim()}.',
      if (card.contacts.isNotEmpty)
        'Emergency contacts: ${card.contacts.map((contact) => '${contact.name}, ${contact.phone}').join('; ')}.',
    ];
    // Medical details are spoken by the device TTS only; do not send the
    // profile contents through a cloud speech fallback.
    try {
      await voice.tts.speak(parts.join(' '), language);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'On-device speech is unavailable. Your medical details were not sent to a cloud voice provider.',
            ),
          ),
        );
      }
    }
  }

  Future<void> _share(BuildContext context, AppLocalizations strings) async {
    if (sharing) return;
    final auth = context.read<AuthProvider>();
    setState(() {
      sharing = true;
      fetchingPacket = true;
      error = null;
    });
    try {
      final packet = await auth.sharePreview();
      if (!context.mounted) return;
      final text = formatMedicalPacket(packet, strings);
      final box = context.findRenderObject() as RenderBox?;
      final origin = box == null
          ? null
          : box.localToGlobal(Offset.zero) & box.size;
      setState(() => fetchingPacket = false);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: Text(strings.medicalShare),
          content: SingleChildScrollView(child: SelectableText(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: Text(MaterialLocalizations.of(dialog).cancelButtonLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(strings.accountShare),
            ),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      setState(() => fetchingPacket = true);
      final latest = await auth.sharePreview();
      if (!context.mounted) return;
      if (jsonEncode(latest) != jsonEncode(packet)) {
        setState(() => error = strings.accountPreviewChanged);
        return;
      }
      // Open the primary emergency contact's WhatsApp chat with the message already filled
      // in, so there is no app or contact to choose. WhatsApp itself never lets an app press
      // Send, so that last tap is the person's. Without a contact or WhatsApp, use the
      // normal share sheet.
      final contacts = auth.card?.contacts ?? const <AccountContact>[];
      final target =
          contacts.where((c) => c.primary).firstOrNull ?? contacts.firstOrNull;
      var opened = false;
      if (target != null) {
        final number = target.phone.replaceAll(RegExp(r'\D'), '');
        try {
          opened = await launchUrl(
            Uri.https('wa.me', '/$number', {'text': text}),
            mode: LaunchMode.externalApplication,
          );
        } on Object {
          opened = false;
        }
      }
      if (!opened) {
        await SharePlus.instance.share(
          ShareParams(
            title: strings.medicalId,
            text: text,
            sharePositionOrigin: origin,
          ),
        );
      }
    } catch (failure) {
      if (mounted) setState(() => error = accountError(failure, strings));
    } finally {
      if (mounted) {
        setState(() {
          sharing = false;
          fetchingPacket = false;
        });
      }
    }
  }
}

class _IdentityCard extends StatelessWidget {
  const _IdentityCard({required this.onDetails, required this.card});
  final MedicalCard card;
  final VoidCallback onDetails;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(21),
        boxShadow: cardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(21),
        child: CustomPaint(
          painter: const _GoldWave(card: true),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        strings.medicalIdBrand,
                        style: const TextStyle(
                          color: gold,
                          fontSize: 15,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Tooltip(
                      message: strings.accountSelfReported,
                      child: const Icon(
                        Icons.info_outline,
                        color: gold,
                        size: 23,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 13),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: SizedBox.square(
                        dimension: 74,
                        child: ColoredBox(
                          color: gold,
                          child: Center(
                            child: Text(
                              card.user.initials,
                              style: const TextStyle(
                                fontSize: 25,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.user.fullName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 23,
                              fontWeight: FontWeight.w900,
                              height: 1.06,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            strings.accountAgeCity(
                              card.user.ageOn(DateTime.now()),
                              card.user.city,
                            ),
                            style: const TextStyle(color: Color(0xffd0cecc)),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Semantics(
                      button: true,
                      label: strings.accountProfileOptions,
                      child: Material(
                        color: paper,
                        borderRadius: BorderRadius.circular(9),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: onDetails,
                          child: const SizedBox.square(
                            dimension: 54,
                            child: Icon(Icons.lock_outline),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                Text(
                  card.contacts.isEmpty
                      ? strings.accountNoContacts
                      : strings.accountContactsAvailable,
                  style: const TextStyle(color: Color(0xffd0cecc)),
                ),
                const SizedBox(height: 12),
                const Divider(color: Color(0xffaaa6a1), height: 1),
                const SizedBox(height: 11),
                IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: _IdFact(
                          Icons.accessible,
                          strings.medicalMobility,
                          card.accessibility.aids.isEmpty
                              ? strings.accountNotProvided
                              : accountOption(
                                  card.accessibility.aids.first,
                                  strings,
                                ),
                        ),
                      ),
                      const VerticalDivider(
                        color: Color(0xff8d8985),
                        width: 12,
                        indent: 3,
                        endIndent: 2,
                      ),
                      Expanded(
                        child: _IdFact(
                          Icons.layers_outlined,
                          strings.medicalAccess,
                          card.accessibility.requirements.isEmpty
                              ? strings.accountNotProvided
                              : accountOption(
                                  card.accessibility.requirements.first,
                                  strings,
                                ),
                        ),
                      ),
                      const VerticalDivider(
                        color: Color(0xff8d8985),
                        width: 12,
                        indent: 3,
                        endIndent: 2,
                      ),
                      Expanded(
                        child: _IdFact(
                          Icons.water_drop_outlined,
                          strings.medicalBlood,
                          card.medical.bloodGroup ?? strings.accountNotProvided,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _IdFact extends StatelessWidget {
  const _IdFact(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      Icon(icon, color: Colors.white, size: 24),
      const SizedBox(height: 3),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(color: Colors.white, fontSize: 11),
      ),
      Text(
        value,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 13,
          fontWeight: FontWeight.w900,
        ),
      ),
    ],
  );
}

class _ShareTile extends StatelessWidget {
  const _ShareTile({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    return Surface(
      color: const Color(0xffffe194),
      padding: EdgeInsets.zero,
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
          child: Row(
            children: [
              const CircleAvatar(
                backgroundColor: gold,
                foregroundColor: ink,
                child: Icon(Icons.ios_share),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      strings.medicalShare,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                    Text(
                      strings.medicalShareCaption,
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut({
    required this.icon,
    required this.title,
    required this.onTap,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Surface(
    padding: EdgeInsets.zero,
    child: InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 13),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: const Color(0xffffe7b1),
                borderRadius: BorderRadius.circular(12),
              ),
              child: SizedBox.square(
                dimension: 36,
                child: Icon(icon, color: ink),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                height: 1.18,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _GoldWave extends CustomPainter {
  const _GoldWave({this.card = false});
  final bool card;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bounds = Offset.zero & size;
    if (card) {
      canvas.drawRect(
        bounds,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xff2a2927), ink],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ).createShader(bounds),
      );
      final paint = Paint()..color = const Color(0xffffc441);
      canvas.drawPath(
        Path()
          ..moveTo(w * .70, 0)
          ..lineTo(w, 0)
          ..lineTo(w, h * .20)
          ..cubicTo(w * .89, h * -.03, w * .81, h * .14, w * .70, 0)
          ..close(),
        paint,
      );
      canvas.drawPath(
        Path()
          ..moveTo(0, h * .83)
          ..lineTo(0, h)
          ..lineTo(w * .30, h)
          ..cubicTo(w * .20, h * .85, w * .07, h * 1.06, 0, h * .83)
          ..close(),
        paint,
      );
    } else {
      final paint = Paint()
        ..shader = const LinearGradient(
          colors: [Color(0xffffc64a), _background],
        ).createShader(Rect.fromLTWH(0, h - 66, w * .62, 66));
      canvas.drawPath(
        Path()
          ..moveTo(0, h - 66)
          ..cubicTo(w * .17, h + 8, w * .22, h - 92, w * .55, h)
          ..lineTo(0, h)
          ..close(),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_GoldWave oldDelegate) => oldDelegate.card != card;
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/auth_provider.dart';
import '../providers/voice_provider.dart';
import '../widgets/design.dart';
import '../widgets/voice_command_panel.dart';
import '../widgets/voice_commands.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.checkBackend = true});
  final bool checkBackend;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.checkBackend) {
        context.read<AppProvider>().checkBackend();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final app = context.watch<AppProvider>();
    final user = context.watch<AuthProvider>().user!;
    return Scaffold(
      bottomNavigationBar: const MainTabs(),
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: warmWash),
        child: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  Row(
                    children: [
                      CircleAvatar(
                        radius: 27,
                        backgroundColor: gold,
                        foregroundColor: ink,
                        child: Text(
                          user.initials,
                          style: const TextStyle(fontWeight: FontWeight.w900),
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(AppLocalizations.of(context)!.welcomeBack),
                            Text(
                              user.firstName,
                              style: Theme.of(context).textTheme.headlineSmall,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        style: IconButton.styleFrom(backgroundColor: paper),
                        tooltip: AppLocalizations.of(context)!.appStatus,
                        icon: const Badge(
                          smallSize: 10,
                          backgroundColor: gold,
                          child: Icon(Icons.notifications_none, size: 28),
                        ),
                        onPressed: () => showModalBottomSheet<void>(
                          context: context,
                          builder: (_) => SafeArea(
                            child: ListTile(
                              title: Text(switch (app.connection) {
                                ConnectionStatus.checking => strings.checking,
                                ConnectionStatus.connected => strings.connected,
                                ConnectionStatus.unavailable => strings.offline,
                              }),
                              trailing: TextButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                  app.checkBackend();
                                },
                                child: Text(strings.retry),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _VoiceCard(title: strings.destinationPrompt),
                  const SizedBox(height: 12),
                  Material(
                    color: paper,
                    elevation: 2,
                    borderRadius: BorderRadius.circular(28),
                    child: ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(28),
                      ),
                      leading: const Icon(Icons.search, size: 27),
                      title: Text(strings.destination),
                      onTap: () => Navigator.pushNamed(context, '/destination'),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Tile(
                          AppLocalizations.of(context)!.publicTransport,
                          Icons.directions_bus_outlined,
                          Photos.train,
                          '/transport',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Tile(
                          strings.facilities,
                          Icons.location_on_outlined,
                          Photos.hospital,
                          '/facilities',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: _Tile(
                          AppLocalizations.of(context)!.profileMedical,
                          Icons.person_outline,
                          Photos.profile,
                          '/profile',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _Tile(
                          strings.sos,
                          Icons.emergency_outlined,
                          Photos.beacon,
                          '/sos',
                          emergency: true,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VoiceCard extends StatelessWidget {
  const _VoiceCard({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(26),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xff292a2e), Color(0xff18191d)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        children: [
          const Positioned(right: -23, top: -36, child: _Glow()),
          const Positioned(left: -29, bottom: -63, child: _Glow()),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 13),
            child: Column(
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 250),
                  child: InkWell(
                    onTap: () => _openVoice(context),
                    child: Text(
                      title,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.headlineSmall
                          ?.copyWith(color: Colors.white),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const _Waveform(),
                    const SizedBox(width: 22),
                    IconButton(
                      tooltip: AppLocalizations.of(context)!.tapSpeak,
                      style: IconButton.styleFrom(
                        backgroundColor: gold,
                        foregroundColor: ink,
                        fixedSize: const Size(72, 72),
                      ),
                      onPressed: () => _openVoice(context),
                      icon: const Icon(Icons.mic_none, size: 41),
                    ),
                    const SizedBox(width: 22),
                    const _Waveform(),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  AppLocalizations.of(context)!.tapSpeak,
                  style: TextStyle(color: Colors.white),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _Glow extends StatelessWidget {
  const _Glow();
  @override
  Widget build(BuildContext context) => Transform.rotate(
    angle: .52,
    child: Container(
      width: 112,
      height: 77,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(36),
        gradient: const LinearGradient(colors: [Color(0xff76521e), gold]),
      ),
    ),
  );
}

class _Waveform extends StatelessWidget {
  const _Waveform();
  @override
  Widget build(BuildContext context) => Row(
    children: [
      for (final height in [12.0, 24.0, 34.0, 40.0, 31.0, 22.0, 12.0])
        Container(
          width: 3,
          height: height,
          margin: const EdgeInsets.symmetric(horizontal: 2),
          decoration: BoxDecoration(
            color: const Color(0xffad9b7c),
            borderRadius: BorderRadius.circular(3),
          ),
        ),
    ],
  );
}

class _Tile extends StatelessWidget {
  const _Tile(
    this.title,
    this.icon,
    this.photo,
    this.route, {
    this.emergency = false,
  });
  final String title;
  final IconData icon;
  final Rect photo;
  final String route;
  final bool emergency;

  @override
  Widget build(BuildContext context) => Surface(
    color: emergency ? honey : paper,
    padding: EdgeInsets.zero,
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(22),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          context.read<VoiceProvider>().stop();
          Navigator.pushNamed(context, route);
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Stack(
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 9),
                  child: SizedBox(
                    height: 68,
                    width: double.infinity,
                    child: ReferencePhoto(photo),
                  ),
                ),
                Positioned(left: 9, bottom: 0, child: IconTile(icon, size: 32)),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 3, 7, 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        height: 1.07,
                      ),
                    ),
                  ),
                  Icon(
                    Icons.chevron_right,
                    color: emergency ? emergencyRed : ink,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The home microphone: listens straight away and opens whichever page was asked for
/// ("open settings", "emergency contacts", "navigate to the station" ...). The shortcuts
/// are for people who prefer not to speak.
void _openVoice(BuildContext context) {
  final l = AppLocalizations.of(context)!;
  unawaited(
    showVoiceCommandPanel(
      context,
      title: l.helpPrompt,
      autoListen: true,
      showExamples: true,
      shortcuts: [
        (Icons.record_voice_over_outlined, l.talkAssistant, '/assistant'),
        (Icons.near_me_outlined, l.navigateSomewhere, '/destination'),
      ],
      onCommand: (command, transcript) async {
        if (context.mounted) runVoiceCommand(context, command);
      },
    ),
  );
}

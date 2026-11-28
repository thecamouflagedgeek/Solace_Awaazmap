import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';
import '../providers/voice_provider.dart';
import '../widgets/language_selector.dart';
import '../widgets/sos_button.dart';
import '../widgets/voice_button.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, this.checkBackend = true});
  final bool checkBackend;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.checkBackend) {
        context.read<AppProvider>().checkBackend();
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      context.read<VoiceProvider>().stop();
    }
  }

  void _open(String route) {
    context.read<VoiceProvider>().stop();
    Navigator.pushNamed(context, route);
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final app = context.watch<AppProvider>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('AwaazMap'),
        actions: [
          IconButton(
            tooltip: strings.settings,
            icon: const Icon(Icons.settings),
            onPressed: () => _open('/settings'),
          ),
        ],
      ),
      bottomNavigationBar: const SafeArea(
        child: Padding(padding: EdgeInsets.all(12), child: SosButton()),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(strings.tagline),
          const SizedBox(height: 20),
          const LanguageSelector(),
          const SizedBox(height: 24),
          Semantics(
            header: true,
            child: Text(
              strings.destinationPrompt,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          const VoiceButton(),
          for (final entry in {
            '/destination': strings.destination,
            '/facilities': strings.facilities,
            '/profile': strings.profile,
          }.entries)
            OutlinedButton(
              onPressed: () => _open(entry.key),
              child: Text(entry.value),
            ),
          Semantics(
            liveRegion: true,
            child: Text(switch (app.connection) {
              ConnectionStatus.checking => strings.checking,
              ConnectionStatus.connected => strings.connected,
              ConnectionStatus.unavailable => strings.offline,
            }),
          ),
          TextButton(onPressed: app.checkBackend, child: Text(strings.retry)),
        ],
      ),
    );
  }
}

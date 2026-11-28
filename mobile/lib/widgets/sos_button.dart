import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../l10n/app_localizations.dart';
import '../providers/voice_provider.dart';

class SosButton extends StatelessWidget {
  const SosButton({super.key, this.compact = false});
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final label = AppLocalizations.of(context)!.sos;
    void open() {
      context.read<VoiceProvider>().stop();
      Navigator.pushNamed(context, '/sos');
    }

    if (compact) {
      return IconButton(
        tooltip: label,
        onPressed: open,
        icon: const Icon(Icons.sos),
      );
    }
    final colors = Theme.of(context).colorScheme;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: colors.error,
        foregroundColor: Colors.white,
        minimumSize: const Size(48, 52),
      ),
      onPressed: open,
      icon: const Icon(Icons.sos),
      label: Text(label),
    );
  }
}

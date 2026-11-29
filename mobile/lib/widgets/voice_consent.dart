import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

class VoiceConsentTile extends StatelessWidget {
  const VoiceConsentTile({super.key, required this.enabled, this.onChanged});

  final bool enabled;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    return SwitchListTile(
      title: Text(l.voiceChatConsent),
      subtitle: Text('${l.voiceStartNotice}\n\n${l.chatPrivacy}'),
      value: enabled,
      onChanged: onChanged,
    );
  }
}

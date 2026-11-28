import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../config/constants.dart';
import '../l10n/app_localizations.dart';
import '../providers/app_provider.dart';

class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key, this.persist});
  final Future<void> Function(String)? persist;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    return InputDecorator(
      decoration: InputDecoration(
        labelText: AppLocalizations.of(context)!.language,
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          isExpanded: true,
          value: app.locale.languageCode,
          onChanged: (code) async {
            if (code == null) return;
            try {
              await app.setLanguage(code);
              await persist?.call(code);
            } on Exception {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      AppLocalizations.of(context)!.languageSaveError,
                    ),
                  ),
                );
              }
            }
          },
          items: [
            for (final language in languageNames.entries)
              DropdownMenuItem(
                value: language.key,
                child: Text(language.value),
              ),
          ],
        ),
      ),
    );
  }
}

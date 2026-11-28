import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../widgets/sos_button.dart';

class DevelopmentScreen extends StatelessWidget {
  const DevelopmentScreen({super.key, required this.title, this.content});
  final String title;
  final Widget? content;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(title),
      actions: const [SosButton(compact: true)],
    ),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: [Text(AppLocalizations.of(context)!.development), ?content],
    ),
  );
}

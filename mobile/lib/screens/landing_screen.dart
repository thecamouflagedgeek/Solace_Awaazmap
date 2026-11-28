import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../l10n/app_localizations.dart';
import '../widgets/design.dart';
import '../widgets/language_selector.dart';

class LandingScreen extends StatelessWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final headline = Theme.of(context).textTheme.headlineLarge;
    return Scaffold(
      body: DecoratedBox(
        decoration: const BoxDecoration(gradient: warmWash),
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: CustomScrollView(
                slivers: [
                  SliverList.list(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(25, 28, 16, 32),
                        child: Row(
                          children: [
                            const IconTile(Icons.accessible_forward, size: 57),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'AwaazMap',
                                style: headline?.copyWith(fontSize: 32),
                              ),
                            ),
                            IconButton(
                              tooltip: strings.language,
                              icon: const Icon(Icons.language),
                              onPressed: () => showModalBottomSheet<void>(
                                context: context,
                                builder: (_) => const SafeArea(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: LanguageSelector(),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 29),
                        child: Semantics(
                          header: true,
                          label: strings.tagline,
                          excludeSemantics: true,
                          child: strings.localeName.startsWith('en')
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Navigate independently.\nNever navigate',
                                      style: headline,
                                    ),
                                    Container(
                                      margin: const EdgeInsets.only(top: 4),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: gold,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Text('alone.', style: headline),
                                    ),
                                  ],
                                )
                              : Text(strings.tagline, style: headline),
                        ),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const AspectRatio(
                          aspectRatio: 1.75,
                          child: ReferencePhoto(Photos.gateway),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(26, 21, 26, 3),
                          child: FilledButton(
                            onPressed: () => Navigator.pushNamed(
                              context,
                              '/auth',
                              arguments: true,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(AppLocalizations.of(context)!.getStarted),
                                SizedBox(width: 15),
                                Icon(Icons.arrow_forward),
                              ],
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () =>
                              Navigator.pushNamed(context, '/auth'),
                          child: Text(
                            AppLocalizations.of(context)!.loginPrompt,
                          ),
                        ),
                        const SizedBox(height: 14),
                      ],
                    ),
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

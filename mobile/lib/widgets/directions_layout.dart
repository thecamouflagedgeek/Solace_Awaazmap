import 'package:flutter/material.dart';

import '../config/app_theme.dart';
import '../widgets/sos_button.dart';

class DirectionsLayout extends StatelessWidget {
  const DirectionsLayout({
    super.key,
    required this.title,
    required this.map,
    required this.children,
    this.action,
    this.bottom,
  });

  final String title;
  final Widget map;
  final List<Widget> children;
  final Widget? action, bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: paper,
    resizeToAvoidBottomInset: false,
    bottomNavigationBar: MediaQuery.viewInsetsOf(context).bottom == 0
        ? bottom
        : null,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, size) {
          final keyboard = MediaQuery.viewInsetsOf(context).bottom;
          final mapHeight = keyboard > 0
              ? 0.0
              : (size.maxHeight * (size.maxHeight < 400 ? .27 : .43)).clamp(
                  0.0,
                  420.0,
                );
          return Column(
            children: [
              SizedBox(
                height: mapHeight,
                child: Offstage(
                  offstage: mapHeight == 0,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      map,
                      if (Navigator.canPop(context))
                        const Positioned(
                          top: 12,
                          left: 12,
                          child: DirectionMapButton(back: true),
                        ),
                      const Positioned(
                        top: 12,
                        right: 12,
                        child: SosButton(compact: true),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    color: paper,
                    border: Border(top: BorderSide(color: ink, width: 3)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.only(
                      bottom: keyboard
                          .clamp(0.0, size.maxHeight * .65)
                          .toDouble(),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(
                          child: Container(
                            margin: const EdgeInsets.only(top: 7),
                            height: 4,
                            width: 34,
                            decoration: BoxDecoration(
                              color: ink,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 5, 16, 5),
                          child: Text(
                            title,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: ink,
                                  fontWeight: FontWeight.w900,
                                ),
                          ),
                        ),
                        Expanded(
                          child: ListView(
                            padding: const EdgeInsets.fromLTRB(16, 5, 16, 12),
                            children: [
                              for (final child in children)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: child,
                                ),
                            ],
                          ),
                        ),
                        if (action != null && keyboard == 0)
                          Container(
                            decoration: const BoxDecoration(
                              color: paper,
                              border: Border(
                                top: BorderSide(color: ink, width: 2),
                              ),
                            ),
                            padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                            child: action,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}

class DirectionMapButton extends StatelessWidget {
  const DirectionMapButton({
    super.key,
    this.back = false,
    this.icon,
    this.label,
    this.onPressed,
  });
  final bool back;
  final IconData? icon;
  final String? label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: back ? MaterialLocalizations.of(context).backButtonTooltip : label,
    onPressed: back ? () => Navigator.maybePop(context) : onPressed,
    icon: Icon(back ? Icons.arrow_back : icon),
    style: IconButton.styleFrom(
      foregroundColor: ink,
      backgroundColor: gold,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: ink, width: 2),
      ),
    ),
  );
}

class DirectionAction extends StatelessWidget {
  const DirectionAction({
    super.key,
    required this.label,
    required this.icon,
    this.onPressed,
  });
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: onPressed,
    icon: Icon(icon),
    label: Text(label),
    style: FilledButton.styleFrom(
      backgroundColor: gold,
      foregroundColor: ink,
      minimumSize: const Size(0, 48),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: const BorderSide(color: ink, width: 2),
      ),
    ),
  );
}

class DirectionCard extends StatelessWidget {
  const DirectionCard({super.key, required this.child, this.color = paper});
  final Widget child;
  final Color color;

  @override
  Widget build(BuildContext context) => Material(
    color: color,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: const BorderSide(color: ink, width: 2),
    ),
    child: Padding(padding: const EdgeInsets.all(12), child: child),
  );
}

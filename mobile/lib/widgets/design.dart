import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import '../config/app_theme.dart';
import 'sos_button.dart';

const cardShadow = [
  BoxShadow(color: Color(0x252f1900), blurRadius: 9, offset: Offset(0, 4)),
];
const warmWash = LinearGradient(
  colors: [paper, Color(0xffffedc4)],
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
);

class ReferencePhoto extends StatelessWidget {
  const ReferencePhoto(
    this.region, {
    super.key,
    this.fit = BoxFit.cover,
    this.asset = 'assets/images/awaazmap-reference.png',
    this.sourceSize = const Size(1536, 1024),
  });
  final String asset;
  final Size sourceSize;
  final Rect region;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) => ClipRect(
    child: FittedBox(
      fit: fit,
      child: SizedBox(
        width: region.width,
        height: region.height,
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: sourceSize.width,
          maxWidth: sourceSize.width,
          minHeight: sourceSize.height,
          maxHeight: sourceSize.height,
          child: Transform.translate(
            offset: -region.topLeft,
            child: Image.asset(
              asset,
              width: sourceSize.width,
              height: sourceSize.height,
              fit: BoxFit.fill,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    ),
  );
}

abstract final class Photos {
  static const gateway = Rect.fromLTRB(112, 533, 508, 783);
  static const avatar = Rect.fromLTRB(592, 195, 648, 251);
  static const train = Rect.fromLTRB(589, 554, 761, 606);
  static const hospital = Rect.fromLTRB(782, 554, 952, 607);
  static const profile = Rect.fromLTRB(590, 701, 762, 748);
  static const beacon = Rect.fromLTRB(785, 702, 951, 748);
}

class Surface extends StatelessWidget {
  const Surface({
    super.key,
    required this.child,
    this.color = paper,
    this.padding = const EdgeInsets.all(16),
  });
  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(22),
      border: Border.all(color: const Color(0xfff0e6d6)),
      boxShadow: cardShadow,
    ),
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key, this.size = 40});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    height: size,
    width: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(size * .26),
      gradient: const LinearGradient(
        colors: [honey, gold],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
    ),
    child: Icon(icon, size: size * .62, color: ink),
  );
}

/// Returns to the home screen from anywhere, dropping the pages in between.
class HomeButton extends StatelessWidget {
  const HomeButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: AppLocalizations.of(context)!.homeTab,
    icon: const Icon(Icons.home_outlined),
    onPressed: () =>
        Navigator.of(context)
            .pushNamedAndRemoveUntil('/home', (route) => false),
  );
}

class DesignPage extends StatelessWidget {
  const DesignPage({
    super.key,
    required this.title,
    required this.children,
    this.bottom,
    this.showSos = true,
    this.showHome = true,
    this.floatingActionButton,
    this.floatingActionButtonLocation = FloatingActionButtonLocation.endFloat,
  });
  final String title;
  final List<Widget> children;
  final Widget? bottom;
  final bool showSos;
  final bool showHome;
  final Widget? floatingActionButton;
  final FloatingActionButtonLocation floatingActionButtonLocation;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Row(
        children: [
          Image.asset(
            'assets/images/logo.png',
            width: 34,
            height: 34,
            fit: BoxFit.contain,
            semanticLabel: 'AwaazMap',
          ),
          const SizedBox(width: 10),
          Flexible(child: Text(title, overflow: TextOverflow.ellipsis)),
        ],
      ),
      actions: [
        if (showHome) const HomeButton(),
        if (showSos) const SosButton(compact: true),
      ],
    ),
    bottomNavigationBar: bottom,
    floatingActionButton: floatingActionButton,
    floatingActionButtonLocation: floatingActionButtonLocation,
    body: DecoratedBox(
      decoration: const BoxDecoration(gradient: warmWash),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          for (final child in children)
            Padding(padding: const EdgeInsets.only(bottom: 14), child: child),
        ],
      ),
    ),
  );
}

class FeatureLink extends StatelessWidget {
  const FeatureLink(
    this.icon,
    this.title,
    this.route, {
    super.key,
    this.subtitle,
  });
  final IconData icon;
  final String title;
  final String route;
  final String? subtitle;

  @override
  Widget build(BuildContext context) => Surface(
    padding: EdgeInsets.zero,
    child: ListTile(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      leading: IconTile(icon),
      title: Text(title),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => Navigator.pushNamed(context, route),
    ),
  );
}

class MainTabs extends StatelessWidget {
  const MainTabs({super.key, this.selected = 0});
  final int selected;

  @override
  Widget build(BuildContext context) => NavigationBar(
    backgroundColor: paper,
    indicatorColor: gold,
    selectedIndex: selected,
    onDestinationSelected: (index) {
      if (index == selected) return;
      const routes = ['/home', '/destination', '/journey-sharing', '/settings'];
      Navigator.pushReplacementNamed(context, routes[index]);
    },
    destinations: [
      NavigationDestination(
        icon: Icon(Icons.home_outlined),
        selectedIcon: Icon(Icons.home),
        label: AppLocalizations.of(context)!.homeTab,
      ),
      NavigationDestination(
        icon: Icon(Icons.map_outlined),
        label: AppLocalizations.of(context)!.navigateTab,
      ),
      NavigationDestination(
        icon: Icon(Icons.schedule),
        label: AppLocalizations.of(context)!.journeysTab,
      ),
      NavigationDestination(
        icon: Icon(Icons.settings_outlined),
        label: AppLocalizations.of(context)!.settingsTab,
      ),
    ],
  );
}

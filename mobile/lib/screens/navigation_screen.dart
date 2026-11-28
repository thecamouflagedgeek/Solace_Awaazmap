import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

import 'package:provider/provider.dart';

import '../config/app_theme.dart';
import '../providers/app_provider.dart';
import '../widgets/voice_consent.dart';
import '../widgets/design.dart';
import '../widgets/sos_button.dart';
import 'voice_choice.dart';

class NavigationScreen extends StatelessWidget {
  const NavigationScreen({super.key});

  void _speak(BuildContext context) => speakWithConsent(
    context,
    '${AppLocalizations.of(context)!.turnDistance}. ${AppLocalizations.of(context)!.turnInstruction}',
    context.read<AppProvider>().locale.toLanguageTag(),
    instruction: true,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(AppLocalizations.of(context)!.navigating),
      actions: [
        PopupMenuButton<String>(
          icon: const Icon(Icons.more_horiz),
          onSelected: (route) {
            if (route == 'voice') {
              showVoiceChoice(context);
            } else {
              Navigator.pushNamed(context, route);
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: '/journey-sharing',
              child: Text(AppLocalizations.of(context)!.journeySharing),
            ),
            PopupMenuItem(
              value: 'voice',
              child: Text(AppLocalizations.of(context)!.voiceOptions),
            ),
            PopupMenuItem(
              value: '/route-preview',
              child: Text(AppLocalizations.of(context)!.routeDetails),
            ),
          ],
        ),
      ],
    ),
    body: Stack(
      fit: StackFit.expand,
      children: [
        const SampleMap(),
        Align(
          alignment: const Alignment(-.29, .02),
          child: Semantics(
            label: AppLocalizations.of(context)!.sampleMarker,
            child: const IconTile(Icons.accessible_forward, size: 49),
          ),
        ),
        SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                child: Surface(
                  child: Row(
                    children: [
                      const IconTile(Icons.turn_right, size: 57),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.of(context)!.turnDistance,
                              style: TextStyle(
                                fontWeight: FontWeight.w900,
                                fontSize: 22,
                              ),
                            ),
                            Text(
                              AppLocalizations.of(context)!.turnInstruction,
                              style: TextStyle(fontSize: 16),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: AppLocalizations.of(context)!.readDirection,
                        icon: const Icon(Icons.volume_up_outlined),
                        onPressed: () => _speak(context),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Chip(label: Text(AppLocalizations.of(context)!.sampleGpsOff)),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 15),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton.filledTonal(
                          tooltip: AppLocalizations.of(context)!
                              .repeatDirection,
                          icon: const Icon(Icons.volume_up_outlined),
                          onPressed: () => _speak(context),
                        ),
                        IconButton.filledTonal(
                          tooltip: AppLocalizations.of(context)!.routeDetails,
                          icon: const Icon(Icons.layers_outlined),
                          onPressed: () =>
                              Navigator.pushNamed(context, '/route-preview'),
                        ),
                        const SosButton(compact: true),
                      ],
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 16),
                child: Surface(
                  child: Row(
                    children: [
                      const Icon(Icons.outlined_flag),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Metric(
                          AppLocalizations.of(context)!.remaining,
                          AppLocalizations.of(context)!.demoRemaining,
                        ),
                      ),
                      Container(
                        width: 1,
                        height: 35,
                        color: const Color(0xffd1c1aa),
                      ),
                      const SizedBox(width: 12),
                      const Icon(Icons.schedule),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _Metric(
                          AppLocalizations.of(context)!.arrivalEstimate,
                          AppLocalizations.of(context)!.demoEta,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label),
      Text(
        value,
        style: const TextStyle(fontSize: 23, fontWeight: FontWeight.w900),
      ),
    ],
  );
}

class SampleMap extends StatelessWidget {
  const SampleMap({super.key});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      painter: const _SampleMapPainter(),
      child: const SizedBox.expand(),
    ),
  );
}

class _SampleMapPainter extends CustomPainter {
  const _SampleMapPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 400, size.height / 620);
    final paint = Paint()..color = const Color(0xffeae3d9);
    canvas.drawRect(const Rect.fromLTWH(0, 0, 400, 620), paint);
    paint.color = const Color(0xffcbd8af);
    for (final block in const [
      Rect.fromLTWH(-11, 120, 96, 113),
      Rect.fromLTWH(244, 300, 46, 78),
      Rect.fromLTWH(360, 200, 63, 58),
      Rect.fromLTWH(2, 377, 89, 64),
    ]) {
      canvas.drawRect(block, paint);
    }
    paint.color = const Color(0xfff9f4ec);
    for (int index = -2; index < 10; index++) {
      final x = index * 60.0;
      paint.strokeWidth = index.isEven ? 8 : 5;
      canvas.drawLine(Offset(x + 135, -20), Offset(x - 155, 645), paint);
      final y = index * 77.0;
      canvas.drawLine(Offset(-15, y), Offset(420, y + 176), paint);
    }
    final route = Path()
      ..moveTo(111, 609)
      ..lineTo(181, 242)
      ..quadraticBezierTo(187, 211, 216, 206)
      ..lineTo(313, 187);
    paint
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 23
      ..color = Colors.white;
    canvas.drawPath(route, paint);
    paint
      ..strokeWidth = 15
      ..color = const Color(0xffffc400);
    canvas.drawPath(route, paint);
    paint
      ..style = PaintingStyle.fill
      ..color = ink;
    final pin = Path()
      ..moveTo(313, 187)
      ..lineTo(301, 165)
      ..lineTo(325, 165)
      ..close();
    canvas.drawPath(pin, paint);
    canvas.drawCircle(const Offset(313, 158), 14, paint);
    paint.color = gold;
    canvas.drawCircle(const Offset(313, 158), 6, paint);
    paint.color = Colors.white;
    canvas.drawCircle(const Offset(137, 465), 22, paint);
    paint.color = ink;
    canvas.drawPath(
      Path()
        ..moveTo(139, 451)
        ..lineTo(124, 478)
        ..lineTo(139, 470)
        ..lineTo(151, 478)
        ..close(),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SampleMapPainter oldDelegate) => false;
}

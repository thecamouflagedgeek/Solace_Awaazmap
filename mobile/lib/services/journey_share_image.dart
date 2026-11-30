import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../models/journey_model.dart';

/// Renders a shareable route card from the journey's actual route and GPS data.
/// It intentionally does not paint decorative streets or infer missing routes.
Future<Uint8List> renderJourneyShareImage(Journey journey) async {
  const width = 1080.0;
  const height = 1350.0;
  const ink = Color(0xff17191c);
  const gold = Color(0xffffc323);
  const paper = Color(0xfffffbf3);
  const mapFill = Color(0xfff1f1ed);
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, width, height));

  final background = Paint()..color = paper;
  canvas.drawRect(const Rect.fromLTWH(0, 0, width, height), background);
  _drawText(canvas, 'AWAAZMAP', const Offset(64, 54), 34, ink, bold: true);
  _drawText(
    canvas,
    'LIVE JOURNEY',
    const Offset(64, 106),
    22,
    const Color(0xff6e716f),
    bold: true,
  );
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(64, 156, 952, 770),
      const Radius.circular(38),
    ),
    Paint()..color = mapFill,
  );

  final route = journey.routeGeometry;
  final current = journey.currentLocation;
  final destination = journey.destination;
  final points = <({double lat, double lon})>[
    ...route.map((p) => (lat: p.latitude, lon: p.longitude)),
    if (current != null) (lat: current.latitude, lon: current.longitude),
    (lat: destination.latitude, lon: destination.longitude),
  ];
  if (points.isNotEmpty) {
    final minLat = points.map((p) => p.lat).reduce((a, b) => a < b ? a : b);
    final maxLat = points.map((p) => p.lat).reduce((a, b) => a > b ? a : b);
    final minLon = points.map((p) => p.lon).reduce((a, b) => a < b ? a : b);
    final maxLon = points.map((p) => p.lon).reduce((a, b) => a > b ? a : b);
    const mapRect = Rect.fromLTWH(112, 204, 856, 668);
    final lonRange = (maxLon - minLon)
        .abs()
        .clamp(0.00001, double.infinity)
        .toDouble();
    final latRange = (maxLat - minLat)
        .abs()
        .clamp(0.00001, double.infinity)
        .toDouble();
    final scale = mathMin(mapRect.width / lonRange, mapRect.height / latRange);
    final drawnWidth = lonRange * scale;
    final drawnHeight = latRange * scale;
    final offsetX = mapRect.left + (mapRect.width - drawnWidth) / 2;
    final offsetY = mapRect.top + (mapRect.height - drawnHeight) / 2;
    Offset project(double lat, double lon) => Offset(
      offsetX + (lon - minLon) * scale,
      offsetY + (maxLat - lat) * scale,
    );

    final grid = Paint()
      ..color = const Color(0xffe4e6e1)
      ..strokeWidth = 2;
    for (var x = 90.0; x <= 990; x += 84) {
      canvas.drawLine(Offset(x, 180), Offset(x, 900), grid);
    }
    for (var y = 190.0; y <= 900; y += 84) {
      canvas.drawLine(Offset(72, y), Offset(1008, y), grid);
    }

    if (route.length > 1) {
      final path = Path()
        ..moveTo(
          project(route.first.latitude, route.first.longitude).dx,
          project(route.first.latitude, route.first.longitude).dy,
        );
      for (final point in route.skip(1)) {
        final plotted = project(point.latitude, point.longitude);
        path.lineTo(plotted.dx, plotted.dy);
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = ink
          ..strokeWidth = 32
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      canvas.drawPath(
        path,
        Paint()
          ..color = gold
          ..strokeWidth = 21
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
      _drawPin(
        canvas,
        project(route.first.latitude, route.first.longitude),
        const Color(0xff26a269),
      );
    }
    if (current != null) {
      final point = project(current.latitude, current.longitude);
      canvas.drawCircle(point, 34, Paint()..color = const Color(0x443b82f6));
      canvas.drawCircle(point, 20, Paint()..color = Colors.white);
      canvas.drawCircle(point, 14, Paint()..color = const Color(0xff1684ef));
      _drawText(
        canvas,
        'YOU ARE HERE',
        point + const Offset(30, -44),
        20,
        ink,
        bold: true,
      );
    }
    _drawPin(
      canvas,
      project(destination.latitude, destination.longitude),
      const Color(0xffe95145),
    );
    _drawText(
      canvas,
      'DESTINATION',
      const Offset(64, 958),
      20,
      const Color(0xff77756f),
      bold: true,
    );
    _drawText(
      canvas,
      journey.destinationName.isEmpty ? 'Destination' : journey.destinationName,
      const Offset(64, 992),
      42,
      ink,
      bold: true,
      maxWidth: 950,
    );
  }

  if (route.length < 2) {
    _drawText(
      canvas,
      'Route geometry is unavailable for this journey.',
      const Offset(128, 530),
      28,
      const Color(0xff6e716f),
      maxWidth: 820,
    );
  }

  canvas.drawRRect(
    RRect.fromRectAndRadius(
      const Rect.fromLTWH(64, 1070, 952, 190),
      const Radius.circular(30),
    ),
    Paint()..color = const Color(0xff202226),
  );
  _drawText(
    canvas,
    'JOURNEY DETAILS',
    const Offset(100, 1105),
    20,
    gold,
    bold: true,
  );
  final distance = journey.remainingM == null
      ? 'Not available'
      : journey.remainingM! >= 1000
      ? '${(journey.remainingM! / 1000).toStringAsFixed(1)} km remaining'
      : '${journey.remainingM!.round()} m remaining';
  final eta = journey.etaMinutes == null
      ? 'ETA not available'
      : '${journey.etaMinutes} min ETA';
  _drawText(
    canvas,
    distance,
    const Offset(100, 1150),
    34,
    Colors.white,
    bold: true,
    maxWidth: 400,
  );
  _drawText(
    canvas,
    eta,
    const Offset(540, 1150),
    34,
    Colors.white,
    bold: true,
    maxWidth: 390,
  );
  final updated = journey.updatedAt.toLocal();
  final stamp =
      '${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}';
  _drawText(
    canvas,
    'Location updated $stamp · Shared from AwaazMap',
    const Offset(100, 1214),
    18,
    const Color(0xffd1d2d1),
    maxWidth: 850,
  );

  final image = await recorder.endRecording().toImage(
    width.toInt(),
    height.toInt(),
  );
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    if (bytes == null) throw StateError('Could not encode the journey image');
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  } finally {
    image.dispose();
  }
}

double mathMin(double a, double b) => a < b ? a : b;

void _drawPin(Canvas canvas, Offset point, Color color) {
  canvas.drawCircle(point, 24, Paint()..color = Colors.white);
  canvas.drawCircle(point, 18, Paint()..color = color);
  canvas.drawCircle(point, 6, Paint()..color = Colors.white);
}

void _drawText(
  Canvas canvas,
  String text,
  Offset offset,
  double size,
  Color color, {
  bool bold = false,
  double maxWidth = 900,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: color,
        fontSize: size,
        fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
        fontFamily: 'Manrope',
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 2,
    ellipsis: '…',
  )..layout(maxWidth: maxWidth);
  painter.paint(canvas, offset);
}

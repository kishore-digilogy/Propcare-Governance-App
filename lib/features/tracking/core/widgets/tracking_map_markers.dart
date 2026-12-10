import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

/// Programmatic map marker bitmaps for tracking sessions.
/// Start / stop / halt / live-travel — drawn with Canvas (no asset images).
class TrackingMapMarkers {
  TrackingMapMarkers._();

  static final Map<String, BitmapDescriptor> _cache = {};

  static Future<BitmapDescriptor> start() => _cached(
        'start_v6',
        () => _paintPinIcon(
          ring: const Color(0xFF16A34A),
          fill: Colors.white,
          glyph: _Glyph.play,
        ),
      );

  static Future<BitmapDescriptor> stop() => _cached(
        'stop_v6',
        () => _paintPinIcon(
          ring: const Color(0xFFDC2626),
          fill: Colors.white,
          glyph: _Glyph.flag,
        ),
      );

  /// Compact pause pin only — no HALT text label.
  static Future<BitmapDescriptor> halt() => _cached(
        'halt_v6_icon_only',
        () => _paintPinIcon(
          ring: const Color(0xFFF97316),
          fill: Colors.white,
          glyph: _Glyph.pause,
          width: 32,
          height: 42,
        ),
      );

  /// Small directional arrow badge pointing North (rotate via Marker.rotation).
  static Future<BitmapDescriptor> directionArrow({
    Color color = const Color(0xFFEA580C),
  }) {
    final key = 'dir_arrow_v1_${color.toARGB32()}';
    return _cached(key, () => _paintDirectionArrow(color: color));
  }

  static Future<BitmapDescriptor> liveTravel({
    required String name,
    String status = 'ON DUTY',
  }) {
    final safe = name.trim().isEmpty ? 'User' : name.trim();
    final letter = safe[0].toUpperCase();
    final short = safe.length > 12 ? '${safe.substring(0, 11)}…' : safe;
    return _cached(
      'live_${safe}_${status}_v4',
      () => _paintLivePin(
        accent: const Color(0xFF22C55E),
        letter: letter,
        name: short,
        status: status,
      ),
    );
  }

  static Future<BitmapDescriptor> _cached(
    String key,
    Future<BitmapDescriptor> Function() builder,
  ) async {
    final hit = _cache[key];
    if (hit != null) return hit;
    final icon = await builder();
    _cache[key] = icon;
    return icon;
  }

  static Future<BitmapDescriptor> _toDescriptor(
    ui.Image image, {
    required double width,
    required double height,
    required double pixelRatio,
  }) async {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return BitmapDescriptor.bytes(
      bytes!.buffer.asUint8List(),
      width: width,
      height: height,
      imagePixelRatio: pixelRatio,
    );
  }

  static Future<BitmapDescriptor> _paintPinIcon({
    required Color ring,
    required Color fill,
    required _Glyph glyph,
    double width = 40,
    double height = 52,
  }) async {
    final w = width;
    final h = height;
    const dpr = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr);

    final cx = w / 2;
    final headR = w * 0.35;
    final headCy = headR + 2;
    final pinPath = Path()
      ..addOval(Rect.fromCircle(center: Offset(cx, headCy), radius: headR))
      ..moveTo(cx - headR * 0.55, headCy + headR * 0.65)
      ..quadraticBezierTo(cx, headCy + headR * 1.55, cx, h - 3)
      ..quadraticBezierTo(cx, headCy + headR * 1.55, cx + headR * 0.55, headCy + headR * 0.65)
      ..close();

    canvas.drawPath(
      pinPath.shift(const Offset(0, 1)),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.2)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
    );
    canvas.drawPath(pinPath, Paint()..color = ring);
    canvas.drawCircle(Offset(cx, headCy), headR * 0.75, Paint()..color = fill);
    canvas.drawCircle(
      Offset(cx, headCy),
      headR * 0.66,
      Paint()
        ..color = ring
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final iconPaint = Paint()
      ..color = ring
      ..style = PaintingStyle.fill;
    final s = headR / 14.0;
    switch (glyph) {
      case _Glyph.play:
        canvas.drawPath(
          Path()
            ..moveTo(cx - 3.5 * s, headCy - 5.5 * s)
            ..lineTo(cx - 3.5 * s, headCy + 5.5 * s)
            ..lineTo(cx + 6 * s, headCy)
            ..close(),
          iconPaint,
        );
      case _Glyph.flag:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 1.8 * s, headCy - 6 * s, 1.8 * s, 12 * s),
            const Radius.circular(1),
          ),
          iconPaint,
        );
        canvas.drawPath(
          Path()
            ..moveTo(cx, headCy - 6 * s)
            ..lineTo(cx + 7 * s, headCy - 2.8 * s)
            ..lineTo(cx, headCy + 0.6 * s)
            ..close(),
          iconPaint,
        );
      case _Glyph.pause:
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx - 5 * s, headCy - 5 * s, 3.2 * s, 10 * s),
            const Radius.circular(1),
          ),
          iconPaint,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(cx + 1.6 * s, headCy - 5 * s, 3.2 * s, 10 * s),
            const Radius.circular(1),
          ),
          iconPaint,
        );
    }

    final image = await recorder.endRecording().toImage(
          (w * dpr).round(),
          (h * dpr).round(),
        );
    return _toDescriptor(image, width: w, height: h, pixelRatio: dpr);
  }

  static Future<BitmapDescriptor> _paintDirectionArrow({
    required Color color,
  }) async {
    const size = 20.0;
    const dpr = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr);

    const cx = size / 2;
    const cy = size / 2;
    const radius = 8.0;

    canvas.drawCircle(
      const Offset(cx, cy + 0.7),
      radius,
      Paint()
        ..color = Colors.black.withValues(alpha: 0.22)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5),
    );
    canvas.drawCircle(
      const Offset(cx, cy),
      radius,
      Paint()..color = Colors.white,
    );
    canvas.drawCircle(
      const Offset(cx, cy),
      radius - 0.8,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final dart = Path()
      ..moveTo(cx, cy - 4.4)
      ..lineTo(cx + 4.0, cy + 3.4)
      ..lineTo(cx, cy + 1.4)
      ..lineTo(cx - 4.0, cy + 3.4)
      ..close();
    canvas.drawPath(dart, Paint()..color = color);

    final image = await recorder.endRecording().toImage(
          (size * dpr).round(),
          (size * dpr).round(),
        );
    return _toDescriptor(image, width: size, height: size, pixelRatio: dpr);
  }

  static Future<BitmapDescriptor> _paintLivePin({
    required Color accent,
    required String letter,
    required String name,
    required String status,
  }) async {
    const w = 118.0;
    const h = 86.0;
    const dpr = 3.0;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr);

    const cx = w / 2;
    const headCy = 18.0;
    const headR = 16.0;

    canvas.drawCircle(Offset(cx, headCy), headR, Paint()..color = accent);
    canvas.drawCircle(
      Offset(cx, headCy),
      headR - 3.2,
      Paint()..color = const Color(0xFF1F2937),
    );
    canvas.drawPath(
      Path()
        ..moveTo(cx - 6.5, headCy + headR - 4)
        ..lineTo(cx, headCy + headR + 11)
        ..lineTo(cx + 6.5, headCy + headR - 4)
        ..close(),
      Paint()..color = accent,
    );

    final letterTp = TextPainter(
      text: TextSpan(
        text: letter,
        style: TextStyle(
          color: accent,
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    letterTp.paint(
      canvas,
      Offset(cx - letterTp.width / 2, headCy - letterTp.height / 2),
    );

    const labelTop = 50.0;
    final labelRect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(4, labelTop, w - 8, 32),
      const Radius.circular(12),
    );
    canvas.drawRRect(labelRect, Paint()..color = const Color(0xFF111827));
    canvas.drawRRect(
      labelRect,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4,
    );

    final nameTp = TextPainter(
      text: TextSpan(
        text: name,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      maxLines: 1,
      ellipsis: '…',
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: w - 20);
    nameTp.paint(canvas, Offset(12, labelTop + 4));

    canvas.drawCircle(
      const Offset(16, labelTop + 22),
      2.6,
      Paint()..color = accent,
    );
    final statusTp = TextPainter(
      text: TextSpan(
        text: status,
        style: TextStyle(
          color: accent,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.3,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    statusTp.paint(canvas, Offset(22, labelTop + 16));

    final image = await recorder.endRecording().toImage(
          (w * dpr).round(),
          (h * dpr).round(),
        );
    return _toDescriptor(image, width: w, height: h, pixelRatio: dpr);
  }
}

enum _Glyph { play, flag, pause }

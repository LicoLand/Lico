import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// A mochi that is kneaded from one cookie outline into the next while it
/// turns.
class MochiLoadingPainter extends LoadingLoopPainter {
  MochiLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: MochiLoadingPainter.new,
    period: Duration(milliseconds: 3200),
    restPhase: 0.2,
  );

  /// Lobe count, depth and offset of each outline. One quarter turn happens
  /// per outline, so the loop closes on a full revolution; the offset sets the
  /// four-lobed one down on its side instead of its corner.
  static const _outlines = [
    (4, 0.095, math.pi / 4),
    (8, 0.055, 0.0),
    (3, 0.12, 0.0),
    (6, 0.075, 0.0),
  ];
  static const _samples = 72;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final step = phase.value * _outlines.length;
    final index = step.floor() % _outlines.length;
    final t = step - step.floor();
    final knead = (t / 0.62).clamp(0.0, 1.0);
    final morph = Curves.easeInOutBack.transform(knead);
    final previous = _outlines[(index - 1) % _outlines.length];
    final next = _outlines[index];
    final rotation = (index + morph) * math.pi / 2;
    final radius = side * 0.44 * (1 - 0.1 * math.sin(math.pi * knead));
    final center = size.center(Offset.zero);

    final outline = Path();
    for (var i = 0; i < _samples; i++) {
      final angle = 2 * math.pi * i / _samples;
      final reach =
          radius *
          (1 +
              _lobes(previous, angle) * (1 - morph) +
              _lobes(next, angle) * morph);
      final point =
          center + Offset.fromDirection(angle + rotation, reach * 0.96);
      i == 0
          ? outline.moveTo(point.dx, point.dy)
          : outline.lineTo(point.dx, point.dy);
    }
    outline.close();

    final paint = Paint()..color = palette.tones[0];
    if (!palette.mono) {
      paint.shader = RadialGradient(
        center: const Alignment(-0.35, -0.45),
        radius: 0.95,
        colors: [
          Color.lerp(palette.tones[0], Colors.white, 0.42)!,
          palette.tones[0],
          Color.lerp(palette.tones[0], palette.tones[2], 0.8)!,
        ],
        stops: const [0, 0.55, 1],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    }
    canvas.drawPath(outline, paint);
    if (!palette.mono && side >= 15) {
      canvas.drawOval(
        Rect.fromCenter(
          center: center + Offset(-radius * 0.34, -radius * 0.44),
          width: radius * 0.42,
          height: radius * 0.26,
        ),
        Paint()..color = Colors.white.withValues(alpha: 0.6),
      );
    }
  }

  static double _lobes((int, double, double) outline, double angle) =>
      outline.$2 * math.cos(outline.$1 * (angle - outline.$3));
}

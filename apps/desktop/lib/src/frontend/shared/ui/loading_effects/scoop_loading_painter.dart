import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// A scoop drops onto a cone, jiggles, is eaten, and the next flavor follows.
class ScoopLoadingPainter extends LoadingLoopPainter {
  ScoopLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: ScoopLoadingPainter.new,
    period: Duration(milliseconds: 4500),
    restPhase: 0.7 / 3,
  );

  static const _landed = 0.24;
  static const _settled = 0.56;
  static const _eaten = 0.82;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final turn = phase.value * 3;
    final flavor = turn.floor() % 3;
    final t = turn - turn.floor();

    canvas
      ..save()
      ..translate((size.width - side) / 2, (size.height - side) / 2)
      ..scale(side);
    // Everything below is in a unit square.
    const tip = Offset(0.5, 0.98);
    canvas
      ..translate(tip.dx, tip.dy)
      ..rotate(0.07 * math.sin(2 * math.pi * t))
      ..translate(-tip.dx, -tip.dy);

    var drop = 0.0;
    var opacity = 1.0;
    var squash = 0.0;
    var scale = 1.0;
    var recoil = 0.0;
    if (t < _landed) {
      final u = t / _landed;
      drop = 0.3 * (1 - u * u);
      opacity = (u * 2.4).clamp(0.0, 1.0);
      scale = 0.7 + 0.3 * u;
    } else if (t < _settled) {
      final v = (t - _landed) / (_settled - _landed);
      final decay = math.pow(1 - v, 1.4);
      squash = 0.24 * math.sin(3 * math.pi * v) * decay;
      recoil = 0.05 * math.sin(math.pi * v) * decay;
    } else if (t > _eaten) {
      scale = 1 - Curves.easeInCubic.transform((t - _eaten) / (1 - _eaten));
    }

    canvas.translate(0, recoil);
    _paintCone(canvas, detailed: side >= 17 && !palette.mono);
    if (scale > 0.01) {
      canvas
        ..translate(0.5, 0.55 - drop)
        ..scale(scale * (1 + squash * 0.7), scale * (1 - squash));
      _paintBall(canvas, palette.tones[flavor], opacity, glossy: side >= 17);
    }
    canvas.restore();
  }

  void _paintCone(Canvas canvas, {required bool detailed}) {
    final cone = Path()
      ..moveTo(0.23, 0.5)
      ..lineTo(0.77, 0.5)
      ..lineTo(0.545, 0.94)
      ..quadraticBezierTo(0.5, 1.02, 0.455, 0.94)
      ..close();
    canvas.drawPath(cone, Paint()..color = palette.crust);
    if (!detailed) return;
    final line = Paint()
      ..color = palette.crustDeep
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.035;
    canvas
      ..save()
      ..clipPath(cone);
    for (final x in const [0.26, 0.44, 0.62, 0.80]) {
      canvas
        ..drawLine(Offset(x, 0.46), Offset(x - 0.24, 1), line)
        ..drawLine(Offset(1 - x, 0.46), Offset(1.24 - x, 1), line);
    }
    canvas.restore();
  }

  /// Painted around the point where the scoop meets the cone.
  void _paintBall(
    Canvas canvas,
    Color color,
    double opacity, {
    required bool glossy,
  }) {
    final body = Path()
      ..addOval(Rect.fromCircle(center: const Offset(0, -0.21), radius: 0.28));
    for (final x in const [-0.2, 0.0, 0.2]) {
      body.addOval(Rect.fromCircle(center: Offset(x, -0.045), radius: 0.1));
    }
    final fill = color.withValues(alpha: color.a * opacity);
    final paint = Paint()..color = fill;
    if (!palette.mono) {
      paint.shader = RadialGradient(
        center: const Alignment(-0.45, -0.6),
        radius: 1.05,
        colors: [
          Color.lerp(color, Colors.white, 0.36)!.withValues(alpha: opacity),
          fill,
        ],
      ).createShader(const Rect.fromLTRB(-0.3, -0.49, 0.3, 0.055));
    }
    canvas.drawPath(body, paint);
    if (glossy && !palette.mono) {
      canvas.drawOval(
        const Rect.fromLTWH(-0.155, -0.4, 0.12, 0.085),
        Paint()..color = Colors.white.withValues(alpha: 0.62 * opacity),
      );
    }
  }
}

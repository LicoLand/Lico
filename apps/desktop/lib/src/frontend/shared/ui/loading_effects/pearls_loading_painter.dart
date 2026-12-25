import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// Three taro balls hop one after another, crouching before the jump and
/// wobbling once they land.
class PearlsLoadingPainter extends LoadingLoopPainter {
  PearlsLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: PearlsLoadingPainter.new,
    period: Duration(milliseconds: 1240),
  );

  static const _stagger = 0.13;
  static const _crouchEnd = 0.10;
  static const _landing = 0.52;
  static const _settled = 0.74;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final radius = math.min(size.width / 7.8, size.height * 0.21);
    final spacing = radius * 2.7;
    final jump = math.min(size.height - radius * 2, radius * 2.2);
    // Between where the balls rest and where they peak, so the group looks
    // centered both moving and still.
    final ground = size.height / 2 + jump / 4 + radius;
    for (var i = 0; i < 3; i++) {
      final (lift, squash) = _pose((phase.value - i * _stagger) % 1.0);
      final x = size.width / 2 + (i - 1) * spacing;
      if (!palette.mono && radius >= 2.4) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(x, ground + radius * 0.12),
            width: radius * 1.7 * (1 - 0.4 * lift),
            height: radius * 0.42,
          ),
          Paint()
            ..color = palette.tones[2].withValues(
              alpha: 0.2 * (1 - 0.7 * lift),
            ),
        );
      }
      canvas
        ..save()
        ..translate(x, ground - lift * jump)
        ..scale(1 + squash * 0.8, 1 - squash);
      _paintBall(
        canvas,
        Offset(0, -radius),
        radius,
        palette.mono ? palette.tones[0] : palette.tones[i],
      );
      canvas.restore();
    }
  }

  /// Height 0..1 and squash (negative while stretched) for one ball.
  static (double, double) _pose(double t) {
    if (t < _crouchEnd) {
      return (0, 0.16 * math.sin(math.pi * t / _crouchEnd));
    }
    if (t < _landing) {
      final u = (t - _crouchEnd) / (_landing - _crouchEnd);
      final speed = math.sin(2 * math.pi * u);
      return (4 * u * (1 - u), -0.12 * speed * speed);
    }
    if (t < _settled) {
      final v = (t - _landing) / (_settled - _landing);
      return (0, 0.3 * math.sin(2 * math.pi * v) * math.pow(1 - v, 1.5));
    }
    return (0, 0);
  }

  void _paintBall(Canvas canvas, Offset center, double radius, Color color) {
    final paint = Paint()..color = color;
    if (!palette.mono) {
      paint.shader = RadialGradient(
        center: const Alignment(-0.4, -0.5),
        radius: 0.95,
        colors: [Color.lerp(color, Colors.white, 0.4)!, color],
      ).createShader(Rect.fromCircle(center: center, radius: radius));
    }
    canvas.drawCircle(center, radius, paint);
    if (!palette.mono && radius >= 3.2) {
      canvas.drawCircle(
        center + Offset(-radius * 0.36, -radius * 0.42),
        radius * 0.2,
        Paint()..color = Colors.white.withValues(alpha: 0.7),
      );
    }
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// Rings spreading from a drop that keeps falling in the same place.
class RippleLoadingPainter extends LoadingLoopPainter {
  RippleLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: RippleLoadingPainter.new,
    period: Duration(milliseconds: 2700),
    restPhase: 0.16,
  );

  static const _rings = 3;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final center = size.center(Offset.zero);
    final stroke = math.max(side * 0.085, 1.2);
    for (var i = 0; i < _rings; i++) {
      final age = (phase.value + i / _rings) % 1.0;
      final reach = Curves.easeOutCubic.transform(age);
      final color = Color.lerp(palette.tones[2], palette.tones[0], age)!;
      canvas.drawCircle(
        center,
        side * 0.1 + (side * 0.4 - stroke / 2) * reach,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke * (1 - 0.6 * age)
          ..color = color.withValues(
            alpha: color.a * math.min(1, age * 8) * math.pow(1 - age, 1.2),
          ),
      );
    }
    final beat = math.pow(math.cos(_rings * math.pi * phase.value), 4);
    canvas.drawCircle(
      center,
      side * (0.09 + 0.035 * beat),
      Paint()..color = palette.tones[2],
    );
  }
}

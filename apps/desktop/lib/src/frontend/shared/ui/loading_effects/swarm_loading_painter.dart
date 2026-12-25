import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// Motes drifting in and out around a shared center.
class SwarmLoadingPainter extends LoadingLoopPainter {
  SwarmLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: SwarmLoadingPainter.new,
    period: Duration(milliseconds: 3600),
  );

  /// Count, whole revolutions per loop, distance and mote size of each shell,
  /// the last two as fractions of the half box. Evenly spaced shells keep the
  /// cloud balanced, and whole revolutions close the loop.
  static const _shells = [(5, 1, 0.74, 0.13), (3, -2, 0.36, 0.17)];

  @override
  void paint(Canvas canvas, Size size) {
    final half = size.shortestSide / 2;
    if (half <= 0) return;
    final center = size.center(Offset.zero);
    for (final (count, rate, distance, radius) in _shells) {
      for (var i = 0; i < count; i++) {
        final breath = math.sin(2 * math.pi * (2 * phase.value + i * 0.38));
        final color = palette.tones[i % 3];
        canvas.drawCircle(
          center +
              Offset.fromDirection(
                2 * math.pi * (rate * phase.value + i / count),
                half * distance * (1 + 0.16 * breath),
              ),
          half * radius * (1 + 0.28 * breath),
          Paint()
            ..color = color.withValues(alpha: color.a * (0.8 + 0.2 * breath)),
        );
      }
    }
  }
}

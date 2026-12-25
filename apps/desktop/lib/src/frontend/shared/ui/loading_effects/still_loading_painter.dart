import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// An ellipsis. A stopped ring reads as a broken one.
class StillLoadingPainter extends LoadingLoopPainter {
  StillLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: StillLoadingPainter.new,
    period: Duration.zero,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide * 0.12;
    final center = size.center(Offset.zero);
    final paint = Paint()..color = palette.quiet;
    for (var i = -1; i <= 1; i++) {
      canvas.drawCircle(center.translate(i * radius * 2.9, 0), radius, paint);
    }
  }
}

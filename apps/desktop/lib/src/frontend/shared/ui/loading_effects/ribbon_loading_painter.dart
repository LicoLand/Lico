import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// A silk ribbon chasing its own tail around a faint track.
class RibbonLoadingPainter extends LoadingLoopPainter {
  RibbonLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: RibbonLoadingPainter.new,
    period: Duration(milliseconds: 1800),
    restPhase: 0.3,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final width = math.max(side * 0.13, 1.6);
    final radius = (side - width) / 2;
    final rect = Rect.fromCircle(center: Offset.zero, radius: radius);
    final breath = 0.5 - 0.5 * math.cos(2 * math.pi * phase.value);
    final sweep = math.pi * (0.45 + 1.1 * breath);
    // Two turns per loop, eased so the head darts and then waits for the tail.
    final head =
        4 * math.pi * phase.value - 0.5 * math.sin(2 * math.pi * phase.value);
    final main = palette.tones[0];
    final tip = palette.mono ? main : palette.tones[2];
    final tail = palette.mono ? main : palette.tones[1];
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..drawCircle(
        Offset.zero,
        radius,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..color = main.withValues(alpha: main.a * 0.14),
      )
      ..rotate(head - sweep - math.pi / 2)
      ..drawArc(
        rect,
        loadingSweepInset,
        sweep - loadingSweepInset,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = width
          ..shader = ui.Gradient.sweep(
            Offset.zero,
            [tail.withValues(alpha: 0), tail, main, tip],
            const [0, 0.35, 0.7, 1],
            TileMode.clamp,
            0,
            sweep,
          ),
      )
      ..drawCircle(
        Offset.fromDirection(sweep, radius),
        width / 2,
        Paint()..color = tip,
      )
      ..restore();
  }
}

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// Two comets circle a twinkling four-point star.
class StarsLoadingPainter extends LoadingLoopPainter {
  StarsLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: StarsLoadingPainter.new,
    period: Duration(milliseconds: 2200),
    restPhase: 0.12,
  );

  static const _tail = math.pi * 0.72;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    final center = size.center(Offset.zero);
    final head = math.max(side * 0.075, 1.1);
    final orbit = side / 2 - head;
    for (var i = 0; i < 2; i++) {
      _paintComet(
        canvas,
        center,
        orbit,
        head * (i == 0 ? 1 : 0.78),
        2 * math.pi * phase.value + math.pi * i,
        palette.tones[i == 0 ? 0 : 2],
      );
    }
    final twinkle = 0.5 + 0.5 * math.sin(4 * math.pi * phase.value);
    _paintStar(
      canvas,
      center,
      side * (0.25 + 0.06 * twinkle),
      math.pi / 2 * phase.value,
      palette.spark,
    );
  }

  void _paintComet(
    Canvas canvas,
    Offset center,
    double orbit,
    double head,
    double angle,
    Color color,
  ) {
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..rotate(angle - _tail);
    canvas
      ..drawArc(
        Rect.fromCircle(center: Offset.zero, radius: orbit),
        loadingSweepInset,
        _tail - loadingSweepInset,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = head * 1.1
          ..shader = ui.Gradient.sweep(
            Offset.zero,
            [
              color.withValues(alpha: 0),
              color.withValues(alpha: color.a * 0.8),
            ],
            const [0, 1],
            TileMode.clamp,
            0,
            _tail,
          ),
      )
      ..drawCircle(
        Offset.fromDirection(_tail, orbit),
        head,
        Paint()..color = color,
      )
      ..restore();
  }

  void _paintStar(
    Canvas canvas,
    Offset center,
    double reach,
    double rotation,
    Color color,
  ) {
    final path = Path();
    for (var i = 0; i < 4; i++) {
      final point = Offset.fromDirection(rotation + i * math.pi / 2, reach);
      final waist = Offset.fromDirection(
        rotation + (i + 0.5) * math.pi / 2,
        reach * 0.16,
      );
      final next = Offset.fromDirection(
        rotation + (i + 1) * math.pi / 2,
        reach,
      );
      if (i == 0) path.moveTo(center.dx + point.dx, center.dy + point.dy);
      path.quadraticBezierTo(
        center.dx + waist.dx,
        center.dy + waist.dy,
        center.dx + next.dx,
        center.dy + next.dy,
      );
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }
}

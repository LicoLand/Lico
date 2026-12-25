import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// A waffle whose nine wells fill with taro cream corner to corner, then empty
/// in the same order.
class WaffleLoadingPainter extends LoadingLoopPainter {
  WaffleLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: WaffleLoadingPainter.new,
    period: Duration(milliseconds: 1900),
    restPhase: 0.34,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    if (side <= 0) return;
    // Below this the wafer's rim would leave no room for the wells.
    final plate = !palette.mono && side >= 17;
    final pad = plate ? side * 0.1 : side * 0.03;
    final gap = plate ? side * 0.07 : side * 0.1;
    final cell = (side - pad * 2 - gap * 2) / 3;
    final origin = Offset((size.width - side) / 2, (size.height - side) / 2);
    if (plate) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          origin & Size.square(side),
          Radius.circular(side * 0.24),
        ),
        Paint()..color = palette.crust,
      );
    }
    final well = Paint()
      ..color = plate
          ? palette.crustDeep.withValues(alpha: 0.5)
          : palette.tones[0].withValues(alpha: palette.tones[0].a * 0.2);
    for (var row = 0; row < 3; row++) {
      for (var column = 0; column < 3; column++) {
        final rect =
            origin +
                Offset(pad + column * (cell + gap), pad + row * (cell + gap)) &
            Size.square(cell);
        final corner = Radius.circular(cell * 0.3);
        canvas.drawRRect(RRect.fromRectAndRadius(rect, corner), well);
        final diagonal = (row + column) / 4;
        final fill = _fill(diagonal);
        if (fill <= 0) continue;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: rect.center,
              width: cell * fill,
              height: cell * fill,
            ),
            corner * fill,
          ),
          Paint()
            ..color = palette.mono
                ? palette.tones[0]
                : Color.lerp(palette.tones[2], palette.tones[0], diagonal)!,
        );
      }
    }
  }

  double _fill(double diagonal) {
    double window(double start, double length) =>
        ((phase.value - start - diagonal * 0.30) / length).clamp(0.0, 1.0);
    final poured = Curves.easeOutBack.transform(window(0.04, 0.18));
    final eaten = Curves.easeInCubic.transform(window(0.54, 0.16));
    return math.max(0, poured * (1 - eaten));
  }
}

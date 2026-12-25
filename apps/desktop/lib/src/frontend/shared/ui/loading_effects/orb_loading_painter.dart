import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/messaging/conversation_motion/orb_waiting_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

/// The assistant's orb, drawn with the inks a loading indicator receives.
class OrbLoadingPainter extends LoadingLoopPainter {
  OrbLoadingPainter(super.phase, super.palette);

  static const loop = LoadingLoopStyle(
    painter: OrbLoadingPainter.new,
    period: Duration(milliseconds: 1600),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (!palette.mono) {
      OrbWaitingPainter(
        phase: phase,
        palette: [palette.tones[0], palette.spark, palette.tones[2]],
        halo: palette.tones[0],
        body: palette.onLight ? palette.tones[0] : null,
      ).paint(canvas, size);
      return;
    }
    // The orb is built from added light, which a dark ink cannot give off.
    final center = size.center(Offset.zero);
    final radius = size.shortestSide * 0.44;
    final breath = const OrbSystem().breath(phase.value);
    canvas
      ..drawCircle(center, radius, Paint()..color = palette.crustDeep)
      ..drawCircle(
        center,
        radius * (0.42 + 0.22 * breath),
        Paint()..color = palette.tones[0],
      );
  }
}

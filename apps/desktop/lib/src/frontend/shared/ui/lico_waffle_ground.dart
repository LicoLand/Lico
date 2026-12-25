import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

/// The cream-waffle ground: a diagonal lattice pressed into the paper.
///
/// It is still, and it eases off toward the middle of the window, where text
/// sits straight on the ground.
final class LicoWaffleGround extends StatelessWidget {
  const LicoWaffleGround({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.infinite,
          painter: _WaffleGroundPainter(
            groove: colors.accent.withValues(alpha: 0.18),
            ridge: colors.surfaceRaised.withValues(alpha: 0.9),
          ),
        ),
      ),
    );
  }
}

final class _WaffleGroundPainter extends CustomPainter {
  const _WaffleGroundPainter({required this.groove, required this.ridge});

  static const double _pitch = 52;

  final Color groove;
  final Color ridge;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final groovePaint = Paint()
      ..color = groove
      ..strokeWidth = 1.6;
    final ridgePaint = Paint()
      ..color = ridge
      ..strokeWidth = 1.6;
    canvas
      ..saveLayer(rect, Paint())
      ..clipRect(rect);
    final reach = size.width + size.height;
    for (var x = -size.height; x < reach; x += _pitch) {
      for (final (from, to) in [
        (Offset(x, 0), Offset(x + size.height, size.height)),
        (Offset(x + size.height, 0), Offset(x, size.height)),
      ]) {
        // Light from above: the lower lip of each groove catches it.
        canvas
          ..drawLine(from.translate(0, 1.5), to.translate(0, 1.5), ridgePaint)
          ..drawLine(from, to, groovePaint);
      }
    }
    canvas
      ..drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader =
              RadialGradient(
                // Reaches the corners once stretched to the window's aspect.
                radius: math.sqrt1_2,
                colors: const [
                  Color(0x73000000),
                  Color(0x99000000),
                  Color(0xFF000000),
                ],
                stops: const [0, 0.45, 1],
                transform: _StretchToAspect(size),
              ).createShader(
                Rect.fromCircle(center: rect.center, radius: size.shortestSide),
              ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_WaffleGroundPainter old) =>
      old.groove != groove || old.ridge != ridge;
}

final class _StretchToAspect extends GradientTransform {
  const _StretchToAspect(this.size);

  final Size size;

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) {
    final center = bounds.center;
    return Matrix4.identity()
      ..translateByDouble(center.dx, center.dy, 0, 1)
      ..scaleByDouble(
        size.width / size.shortestSide,
        size.height / size.shortestSide,
        1,
        1,
      )
      ..translateByDouble(-center.dx, -center.dy, 0, 1);
  }
}

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/lico_loading_effect.dart';
import 'package:licoup/src/frontend/shared/ui/lico_quarter_ring_spinner.dart';

/// The one small "still working" mark, drawn in the selected loading style.
///
/// A mark with a [value] reports measured progress and is always the ring.
/// Reduced motion holds the style at rest without scheduling frames.
class LicoLoadingIndicator extends StatelessWidget {
  const LicoLoadingIndicator({
    super.key,
    this.size = 24,
    this.strokeWidth = 2,
    this.color,
    this.value,
    this.semanticsLabel,
  });

  final double size;
  final double strokeWidth;
  final Color? color;
  final double? value;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final effect = LicoLoadingEffectScope.maybeOf(context);
    return Semantics(
      label: semanticsLabel,
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: size,
          child: TickerMode(
            enabled:
                (effect?.animated ?? true) &&
                !MediaQuery.disableAnimationsOf(context),
            child: value == null && effect != null
                ? effect.buildIndicator(
                    context,
                    size: size,
                    strokeWidth: strokeWidth,
                    color: color,
                  )
                : LicoQuarterRingSpinner(
                    value: value,
                    size: size,
                    strokeWidth: strokeWidth,
                    color: color,
                  ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/messaging/conversation_motion/orb_waiting_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_effect.dart';

/// What a reply bubble shows before the Agent has written anything, drawn in
/// the selected loading style.
class AgentWaitingIndicator extends StatelessWidget {
  const AgentWaitingIndicator({
    super.key,
    this.size = const Size(36, 26),
    this.effect,
    this.animate = true,
  });

  final Size size;

  /// The style to draw instead of the selected one.
  final LicoLoadingEffect? effect;

  /// Whether the style may move; a style at rest shows its finished picture.
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final effect = this.effect ?? LicoLoadingEffectScope.maybeOf(context);
    return TickerMode(
      enabled:
          animate &&
          (effect?.animated ?? true) &&
          !MediaQuery.disableAnimationsOf(context),
      child: effect == null
          ? OrbWaitingIndicator(active: true, size: size.height * 0.7)
          : ExcludeSemantics(
              child: RepaintBoundary(
                child: SizedBox.fromSize(
                  size: size,
                  child: effect.buildWaiting(context, size.height),
                ),
              ),
            ),
    );
  }
}

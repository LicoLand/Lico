import 'package:flutter/widgets.dart';

import 'package:licoup/src/frontend/shared/messaging/conversation_motion/conversation_motion_geometry.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';

typedef LicoLoadingIndicatorBuilder =
    Widget Function(
      BuildContext context,
      double size,
      double strokeWidth,
      Color? color,
    );

typedef ConversationMotionBuilder =
    Widget Function(
      BuildContext context,
      ConversationMotionPresentation presentation,
    );

/// One loading style. It is drawn only for a mounted loading indicator or an
/// active conversation scene; data reads never depend on this contract.
class LicoLoadingEffect {
  /// A style made of widgets.
  const LicoLoadingEffect({
    required this.id,
    required this.englishLabel,
    required this.chineseLabel,
    required LicoLoadingIndicatorBuilder this.indicatorBuilder,
    this.waitingBuilder,
    this.conversationBuilder,
    this.animated = true,
  }) : loop = null;

  /// A style that is one looping painter wherever it appears.
  const LicoLoadingEffect.loop({
    required this.id,
    required this.englishLabel,
    required this.chineseLabel,
    required LoadingLoopStyle this.loop,
    this.waitingBuilder,
    this.conversationBuilder,
    this.animated = true,
  }) : indicatorBuilder = null;

  final String id;
  final String englishLabel;
  final String chineseLabel;
  final LoadingLoopStyle? loop;
  final LicoLoadingIndicatorBuilder? indicatorBuilder;

  /// Replaces the indicator in the reply bubble of an Agent that has not
  /// written anything yet, a box wider than it is tall.
  final LicoLoadingIndicatorBuilder? waitingBuilder;
  final ConversationMotionBuilder? conversationBuilder;
  final bool animated;

  Widget buildIndicator(
    BuildContext context, {
    required double size,
    required double strokeWidth,
    Color? color,
  }) =>
      indicatorBuilder?.call(context, size, strokeWidth, color) ??
      LoadingLoop(style: loop!, color: color);

  Widget buildWaiting(BuildContext context, double height) =>
      waitingBuilder?.call(context, height, 2, null) ??
      buildIndicator(context, size: height, strokeWidth: 2);
}

/// Replace this scope to load another renderer without replacing its content.
class LicoLoadingEffectScope extends InheritedWidget {
  const LicoLoadingEffectScope({
    super.key,
    required this.effect,
    required super.child,
  });

  final LicoLoadingEffect effect;

  static LicoLoadingEffect? maybeOf(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<LicoLoadingEffectScope>()
      ?.effect;

  @override
  bool updateShouldNotify(LicoLoadingEffectScope oldWidget) =>
      oldWidget.effect != effect;
}

class ConversationMotionPresentation {
  const ConversationMotionPresentation({
    required this.identity,
    required this.assembled,
    required this.enabled,
    required this.anchors,
    required this.glyph,
    required this.onAssembled,
  });

  final Object identity;
  final bool assembled;
  final bool enabled;
  final ConversationMotionAnchors anchors;
  final ConversationMotionGlyph? glyph;
  final VoidCallback onAssembled;
}

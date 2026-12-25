import 'package:flutter/material.dart';

import 'package:licoup/src/contracts/presentation/loading_effect_preference.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion/conversation_particle_field.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion/orb_waiting_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_effect.dart';
import 'package:licoup/src/frontend/shared/ui/lico_quarter_ring_spinner.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/mochi_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/orb_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/pearls_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/ribbon_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/ripple_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/scoop_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/stars_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/still_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/swarm_loading_painter.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/waffle_loading_painter.dart';

/// The compiled loading styles, in the order Settings offers them.
///
/// To add one: write a [LoadingLoopPainter] with its `loop`, give it an id in
/// [LoadingEffectIds], and list it here. Settings, themes, buttons and reply
/// bubbles pick it up from this list.
const builtInLoadingEffects = <LicoLoadingEffect>[
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.pearls,
    englishLabel: 'Taro balls',
    chineseLabel: '芋圆',
    loop: PearlsLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.mochi,
    englishLabel: 'Mochi',
    chineseLabel: '麻薯',
    loop: MochiLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.waffle,
    englishLabel: 'Waffle',
    chineseLabel: '华夫格',
    loop: WaffleLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.scoop,
    englishLabel: 'Ice cream',
    chineseLabel: '冰淇淋',
    loop: ScoopLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.stars,
    englishLabel: 'Star trails',
    chineseLabel: '星轨',
    loop: StarsLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.ribbon,
    englishLabel: 'Ribbon',
    chineseLabel: '丝带',
    loop: RibbonLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.ripple,
    englishLabel: 'Ripple',
    chineseLabel: '涟漪',
    loop: RippleLoadingPainter.loop,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.particles,
    englishLabel: 'Particles',
    chineseLabel: '粒子',
    loop: SwarmLoadingPainter.loop,
    conversationBuilder: _particleConversation,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.orb,
    englishLabel: 'Glowing orb',
    chineseLabel: '光球',
    loop: OrbLoadingPainter.loop,
    waitingBuilder: _orbWaiting,
  ),
  LicoLoadingEffect(
    id: LoadingEffectIds.ring,
    englishLabel: 'Ring',
    chineseLabel: '圆环',
    indicatorBuilder: _ring,
    waitingBuilder: _ringWaiting,
  ),
  LicoLoadingEffect.loop(
    id: LoadingEffectIds.still,
    englishLabel: 'Static',
    chineseLabel: '静止',
    loop: StillLoadingPainter.loop,
    animated: false,
  ),
];

/// Resolves a stored preference against the style the active theme names.
///
/// Anything that is not a compiled style, including "follow the theme" itself,
/// takes [themeEffectId]; a theme that names none gets the first style.
LicoLoadingEffect loadingEffectForId(String id, {String? themeEffectId}) =>
    _compiledEffect(id) ??
    _compiledEffect(themeEffectId) ??
    builtInLoadingEffects.first;

LicoLoadingEffect? _compiledEffect(String? id) {
  for (final effect in builtInLoadingEffects) {
    if (effect.id == id) return effect;
  }
  return null;
}

Widget _orbWaiting(
  BuildContext context,
  double size,
  double strokeWidth,
  Color? color,
) => Center(child: OrbWaitingIndicator(active: true, size: size * 0.7));

Widget _ring(
  BuildContext context,
  double size,
  double strokeWidth,
  Color? color,
) => LicoQuarterRingSpinner(strokeWidth: strokeWidth, color: color);

Widget _ringWaiting(
  BuildContext context,
  double size,
  double strokeWidth,
  Color? color,
) => Center(
  child: SizedBox.square(
    dimension: size,
    child: LicoQuarterRingSpinner(
      strokeWidth: strokeWidth,
      color: color ?? LoadingPalette.of(context, null).tones[0],
    ),
  ),
);

Widget _particleConversation(
  BuildContext context,
  ConversationMotionPresentation presentation,
) => ConversationParticleField(
  key: ValueKey(presentation.identity),
  assembled: presentation.assembled,
  anchors: ConversationMotionAnchors(
    content: Rect.fromCenter(
      center: presentation.anchors.content.center,
      width: presentation.anchors.content.shortestSide * 0.62,
      height: presentation.anchors.content.shortestSide * 0.62,
    ),
    avatar: presentation.anchors.avatar,
    composer: presentation.anchors.composer,
  ),
  avatarGlyph: presentation.glyph,
  onAssembled: presentation.onAssembled,
);

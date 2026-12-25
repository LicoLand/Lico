import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/lico_elevation.dart';
import 'package:licoup/src/frontend/shared/ui/lico_glass.dart';
import 'package:licoup/src/frontend/shared/ui/messaging_desktop_tokens.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

/// Shared clear-glass chrome for messaging conversation overlays: header
/// identity capsule, header icon buttons, and the floating composer field.
/// In dark, fill / blur / shadow come from [MessagingDesktopMetrics] overlay
/// tokens and the rim is the glass owner's broad specular light field. Light
/// presets paint an opaque palette surface: `surfaceRaised` for floating
/// cards, `surface` for the chrome that sits in the conversation.
class MessagingConversationOverlayGlass extends StatelessWidget {
  const MessagingConversationOverlayGlass({
    super.key,
    required this.child,
    required this.borderRadius,
    this.focused = false,
    this.readabilityVeil = false,
    this.veilFill,
    this.drawRim = true,
    this.frostedPopover = false,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool focused;
  final bool drawRim;

  /// Marks a floating card over live content. Dark layers a black readability
  /// veil under the shared overlay-glass wash; light needs none because its
  /// card is opaque. Defaults to
  /// [MessagingDesktopMetrics.conversationOverlayReadabilityVeilFill] unless
  /// [veilFill] is provided.
  final bool readabilityVeil;

  /// Optional override for the black readability veil (e.g. the stronger
  /// group-roster mask). Ignored when [readabilityVeil] is false.
  final Color? veilFill;

  /// Small interactive popovers keep their translucent smoky fill and live
  /// backdrop blur even over an animated ambient ground.
  final bool frostedPopover;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final isDark = colors.isDark;
    final veiled = readabilityVeil && isDark;
    final content = veiled
        ? Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: ColoredBox(
                  color: MessagingDesktopMetrics.conversationOverlayGlassFill,
                ),
              ),
              Positioned.fill(
                child: DecoratedBox(
                  key: const Key(
                    'messaging-conversation-overlay-readability-veil',
                  ),
                  decoration: BoxDecoration(
                    color:
                        veilFill ??
                        MessagingDesktopMetrics
                            .conversationOverlayReadabilityVeilFill,
                    borderRadius: borderRadius,
                  ),
                ),
              ),
              child,
            ],
          )
        : child;
    final fill = !isDark
        ? (readabilityVeil ? colors.surfaceRaised : colors.surface)
        : veiled
        ? Colors.transparent
        : frostedPopover
        ? const Color(0x6B0A0B10)
        : MessagingDesktopMetrics.conversationOverlayGlassFill;
    final shadows = !isDark && readabilityVeil
        ? LicoElevation.raised.shadows(colors)
        : MessagingDesktopMetrics.conversationOverlayGlassShadows(
            isDark: isDark,
          );
    return LicoGlass(
      borderRadius: borderRadius,
      allowBackdropOverAmbient: frostedPopover,
      fill: fill,
      shadows: focused
          ? [
              BoxShadow(
                color: isDark ? colors.accentGlow : colors.brandGlow,
                blurRadius: 14,
              ),
              ...shadows,
            ]
          : shadows,
      size: LicoGlassSize.large,
      readBackdrop: true,
      blurSigma: frostedPopover
          ? 18
          : MessagingDesktopMetrics.conversationOverlayGlassBlurSigma,
      drawRim: drawRim,
      trackLight: true,
      gelPress: false,
      focused: focused,
      focusColor: focused ? colors.selectionInk.withValues(alpha: 0.6) : null,
      focusWidth: 1,
      child: content,
    );
  }
}

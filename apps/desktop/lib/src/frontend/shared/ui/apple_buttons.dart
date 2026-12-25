import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/apple_control_metrics.dart';
import 'package:licoup/src/frontend/shared/ui/apple_glass.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';
import 'package:licoup/src/frontend/shared/ui/lico_typography.dart';

/// Shared Apple-leaning button styles for remaining page actions.
abstract final class AppleControlButtons {
  static ButtonStyle glassFilled(
    LicoThemeColors colors, {
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    final family = fontFamily ?? LicoTypography.platformSansFamily;
    final fallback = fontFamilyFallback ?? LicoTypography.sansFallback;
    // Primary: dark = accent-tinted glass with a soft accent glow; light =
    // the flat brand fill.
    final base = colors.isDark
        ? colors.accent.withValues(alpha: 0.22)
        : colors.primary;
    return ButtonStyle(
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: WidgetStatePropertyAll(
        colors.isDark
            ? colors.brandGlow.withValues(alpha: 0.5)
            : Colors.transparent,
      ),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        final active =
            states.contains(WidgetState.pressed) ||
            states.contains(WidgetState.hovered);
        if (states.contains(WidgetState.disabled)) {
          return colors.isDark
              ? base.withValues(alpha: 0.35)
              : colors.brandSurface;
        }
        if (!colors.isDark) {
          return active ? colors.primaryStrong : base;
        }
        if (states.contains(WidgetState.pressed)) {
          return Color.alphaBlend(colors.pressedOverlay, base);
        }
        return active ? Color.alphaBlend(colors.hoverOverlay, base) : base;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          // A faded white label would vanish on a pale violet body, so the
          // light label dims within the violet family instead.
          return colors.isDark
              ? colors.textMuted
              : colors.selectionInk.withValues(alpha: 0.55);
        }
        return colors.isDark ? colors.accent : colors.textOnPrimary;
      }),
      side: WidgetStateProperty.resolveWith((states) {
        if (!colors.isDark) {
          return _lightFocusRing(colors, states) ?? BorderSide.none;
        }
        final enabled = !states.contains(WidgetState.disabled);
        return BorderSide(
          color: colors.accent.withValues(alpha: enabled ? 0.5 : 0.2),
          width: AppleControlMetrics.hairline,
        );
      }),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: family,
          fontFamilyFallback: fallback,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.08,
        ),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      ),
      minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
      shape: WidgetStatePropertyAll(
        ContinuousRoundedBorder(
          borderRadius: BorderRadius.circular(
            AppleControlMetrics.controlCornerRadius,
          ),
        ),
      ),
    );
  }

  static ButtonStyle glassOutlined(
    LicoThemeColors colors, {
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    final family = fontFamily ?? LicoTypography.platformSansFamily;
    final fallback = fontFamilyFallback ?? LicoTypography.sansFallback;
    // Secondary: dark = black-mask glass (40%) with a faint white hairline;
    // light = the paper surface inside a cream hairline.
    final base = colors.isDark ? const Color(0x66000000) : colors.surface;
    return ButtonStyle(
      elevation: const WidgetStatePropertyAll(0),
      shadowColor: const WidgetStatePropertyAll(Colors.transparent),
      backgroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return base.withValues(alpha: 0.5);
        }
        if (states.contains(WidgetState.hovered) ||
            states.contains(WidgetState.pressed)) {
          return Color.alphaBlend(colors.hoverOverlay, base);
        }
        return base;
      }),
      foregroundColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return colors.isDark ? colors.textMuted : colors.textDisabled;
        }
        return colors.isDark ? colors.text : colors.textSecondary;
      }),
      side: WidgetStateProperty.resolveWith((states) {
        if (!colors.isDark) {
          return _lightFocusRing(colors, states) ??
              BorderSide(
                color: colors.line,
                width: AppleControlMetrics.hairline,
              );
        }
        final enabled = !states.contains(WidgetState.disabled);
        return BorderSide(
          color: enabled ? const Color(0x1AFFFFFF) : const Color(0x0DFFFFFF),
          width: AppleControlMetrics.hairline,
        );
      }),
      textStyle: WidgetStatePropertyAll(
        TextStyle(
          fontFamily: family,
          fontFamilyFallback: fallback,
          fontSize: 13,
          fontWeight: colors.isDark ? FontWeight.w500 : FontWeight.w600,
          letterSpacing: -0.08,
        ),
      ),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      ),
      minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
      shape: WidgetStatePropertyAll(
        ContinuousRoundedBorder(
          borderRadius: BorderRadius.circular(
            AppleControlMetrics.controlCornerRadius,
          ),
        ),
      ),
    );
  }

  /// Style for a [FilledButton] that is not its card's single primary action.
  /// Light presets keep the brand fill scarce, so it takes the secondary
  /// surface there. Null in dark, where the tinted glass is already quiet.
  static ButtonStyle? lightSecondary(LicoThemeColors colors) {
    if (colors.isDark) return null;
    final secondary = glassOutlined(colors);
    // Colors only: type and geometry stay with the theme the button inherits.
    return ButtonStyle(
      backgroundColor: secondary.backgroundColor,
      foregroundColor: secondary.foregroundColor,
      side: secondary.side,
      backgroundBuilder: flatBackground,
    );
  }

  /// Keeps a filled button that owns its color flat where primaries are
  /// raised: the raised body is painted in the brand color only.
  static Widget flatBackground(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => child ?? const SizedBox.shrink();

  static ButtonStyle glassText(
    LicoThemeColors colors, {
    String? fontFamily,
    List<String>? fontFamilyFallback,
  }) {
    final family = fontFamily ?? LicoTypography.platformSansFamily;
    final fallback = fontFamilyFallback ?? LicoTypography.sansFallback;
    return TextButton.styleFrom(
      foregroundColor: colors.selectionInk,
      disabledForegroundColor: colors.textDisabled,
      textStyle: TextStyle(
        fontFamily: family,
        fontFamilyFallback: fallback,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.08,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      minimumSize: const Size(0, 32),
      shape: ContinuousRoundedBorder(
        borderRadius: BorderRadius.circular(
          AppleControlMetrics.controlCornerRadius,
        ),
      ),
    );
  }
}

BorderSide? _lightFocusRing(LicoThemeColors colors, Set<WidgetState> states) =>
    states.contains(WidgetState.focused)
    ? BorderSide(
        color: colors.selectionInk,
        width: 2,
        strokeAlign: BorderSide.strokeAlignOutside,
      )
    : null;

/// Compact glass action used by toolbars and page headers.
class AppleGlassActionButton extends StatelessWidget {
  const AppleGlassActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.emphasized = false,
    this.danger = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool emphasized;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final enabled = onPressed != null;
    final foreground = !enabled
        ? colors.textDisabled
        : danger
        ? colors.error
        : colors.text;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(
          AppleControlMetrics.controlCornerRadius,
        ),
        child: AppleGlassSurface(
          borderRadius: BorderRadius.circular(
            AppleControlMetrics.controlCornerRadius,
          ),
          focused: emphasized && enabled,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 15, color: foreground),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: foreground,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_pane_card.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

enum LicoApprovalActionKind { deny, secondary, primary }

final class LicoApprovalAction {
  const LicoApprovalAction({
    required this.label,
    required this.kind,
    this.onPressed,
    this.key,
  });

  final String label;
  final LicoApprovalActionKind kind;

  /// Null while the decision cannot be taken.
  final VoidCallback? onPressed;
  final Key? key;
}

/// One request that waits for the user: a lock tile, what is asked, and the
/// decision. It carries the gold family, waffle-textured in light and glowing
/// in dark, because gold always means "waiting for you".
final class LicoApprovalCard extends StatelessWidget {
  const LicoApprovalCard({
    super.key,
    required this.message,
    required this.actions,
    this.detail = '',
    this.busy = false,
    this.messageKey,
  });

  static const double maxWidth = 520;
  static const double _cardRadius = 16;
  static const double _controlRadius = 10;
  static const double _tileExtent = 34;

  /// Narrowest card that keeps the message readable beside two actions.
  static const double _inlineWidth = 380;

  final String message;

  /// What the request would use, under the message.
  final String detail;
  final List<LicoApprovalAction> actions;

  /// A decision is on its way to the Agent.
  final bool busy;
  final Key? messageKey;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final radius = BorderRadius.circular(_cardRadius);
    final body = Row(
      children: [
        _tile(colors),
        const SizedBox(width: 14),
        Expanded(child: _copy(colors)),
      ],
    );
    // A button text style replaces the theme's, so it restates the family.
    final family = Theme.of(context).textTheme.bodyMedium;
    final label = TextStyle(
      fontFamily: family?.fontFamily,
      fontFamilyFallback: family?.fontFamilyFallback,
      fontSize: 13,
      fontWeight: FontWeight.w600,
      height: 1.5,
    );
    final buttons = [
      for (final action in actions) _button(colors, label, action),
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: maxWidth),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: ContinuousRoundedBorder(borderRadius: radius),
          shadows: colors.isDark
              ? [BoxShadow(color: colors.brandGlow, blurRadius: 18)]
              : null,
        ),
        child: ClipPath.shape(
          shape: ContinuousRoundedBorder(borderRadius: radius),
          child: DecoratedBox(
            decoration: continuousHairlineDecoration(
              color: colors.isDark ? colors.brandSurface : colors.accentSurface,
              borderRadius: radius,
              stroke: colors.isDark ? colors.brandBorder : colors.accentBorder,
            ),
            child: CustomPaint(
              painter: colors.isDark
                  ? null
                  : _ApprovalWafflePainter(
                      colors.accent.withValues(alpha: 0.145),
                    ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 18,
                  vertical: 14,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final inline =
                        buttons.length <= 2 &&
                        constraints.maxWidth + 36 >=
                            MediaQuery.textScalerOf(
                              context,
                            ).scale(_inlineWidth);
                    if (inline) {
                      return Row(
                        children: [
                          Expanded(child: body),
                          for (final (index, button) in buttons.indexed)
                            Padding(
                              padding: EdgeInsets.only(
                                left: index == 0 ? 14 : 8,
                              ),
                              child: button,
                            ),
                        ],
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        body,
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.end,
                          spacing: 8,
                          runSpacing: 8,
                          children: buttons,
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _tile(LicoThemeColors colors) {
    final ink = colors.isDark ? colors.primaryStrong : colors.accent;
    return Container(
      width: _tileExtent,
      height: _tileExtent,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: colors.isDark
            ? colors.text.withValues(alpha: 0.06)
            : colors.surface,
        shape: ContinuousRoundedBorder(
          borderRadius: BorderRadius.circular(_controlRadius),
          side: BorderSide(
            color: colors.isDark ? colors.brandBorder : colors.line,
          ),
        ),
      ),
      child: busy
          ? LicoLoadingIndicator(size: 15, strokeWidth: 1.8, color: ink)
          : Icon(Icons.lock_outline_rounded, size: 16, color: ink),
    );
  }

  Widget _copy(LicoThemeColors colors) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        message,
        key: messageKey,
        style: TextStyle(color: colors.text, fontSize: 13, height: 1.5),
      ),
      if (detail.isNotEmpty)
        Text(
          detail,
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 12,
            height: 1.5,
          ),
        ),
    ],
  );

  Widget _button(
    LicoThemeColors colors,
    TextStyle label,
    LicoApprovalAction action,
  ) {
    final shape = ContinuousRoundedBorder(
      borderRadius: BorderRadius.circular(_controlRadius),
    );
    final geometry = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size.zero),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      ),
      textStyle: WidgetStatePropertyAll(label),
    );
    final primary = action.kind == LicoApprovalActionKind.primary;
    if (primary && !colors.isDark) {
      return FilledButton(
        key: action.key,
        onPressed: action.onPressed,
        style: geometry.copyWith(shape: WidgetStatePropertyAll(shape)),
        child: Text(action.label),
      );
    }
    final button = TextButton(
      key: action.key,
      onPressed: action.onPressed,
      style: TextButton.styleFrom(
        foregroundColor: switch (action.kind) {
          LicoApprovalActionKind.deny => colors.error,
          LicoApprovalActionKind.secondary => colors.textSecondary,
          LicoApprovalActionKind.primary => colors.textOnSelection,
        },
        disabledForegroundColor: primary
            ? colors.textOnSelection.withValues(alpha: 0.6)
            : null,
        backgroundColor: primary
            ? colors.selectionInk
            : colors.isDark
            ? LicoPaneGlass.contentInnerCardFill
            : colors.surface,
        disabledBackgroundColor: primary
            ? colors.selectionInk.withValues(alpha: 0.4)
            : null,
        shape: primary
            ? shape
            : shape.copyWith(side: BorderSide(color: colors.line)),
      ).merge(geometry),
      child: Text(action.label),
    );
    if (!primary) return button;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(_controlRadius),
        boxShadow: [BoxShadow(color: colors.accentGlow, blurRadius: 12)],
      ),
      child: button,
    );
  }
}

/// Two 45° crosshatch passes of a 1 px warm-tan groove, 9 px apart.
final class _ApprovalWafflePainter extends CustomPainter {
  const _ApprovalWafflePainter(this.groove);

  final Color groove;

  static const _pitch = 9.0 * 1.4142135623730951;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = groove
      ..strokeWidth = 1;
    for (
      var x = -(size.height / _pitch).ceil() * _pitch;
      x <= size.width + size.height;
      x += _pitch
    ) {
      canvas
        ..drawLine(Offset(x, 0), Offset(x - size.height, size.height), paint)
        ..drawLine(Offset(x, 0), Offset(x + size.height, size.height), paint);
    }
  }

  @override
  bool shouldRepaint(_ApprovalWafflePainter oldDelegate) =>
      oldDelegate.groove != groove;
}

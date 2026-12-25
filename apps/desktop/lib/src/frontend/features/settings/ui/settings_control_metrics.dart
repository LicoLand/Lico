/// Shared control geometry for settings surfaces: every selection control
/// (dropdown, segmented control) renders at the same height and width, and
/// settings action buttons use the same height, so rows in one section line
/// up with rows in every other section.
///
/// A component nested inside a framed control keeps one margin on every side
/// that faces the frame interior — a trailing inset matches top, bottom and
/// right; a leading inset matches top, bottom and left; a corner inset
/// matches its two adjacent sides — using `LicoContentSpacing.inline`. Fills
/// for such nested components come from the neutral elevation steps (for
/// example `surfaceSunken`), never from brand tints.
library;

import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/shared/ui/apple_buttons.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

const double settingsControlHeight = 36;
const double settingsControlWidth = 320;

/// Widest a settings column grows, so a row's label and its trailing control
/// stay close enough to read as one line in a wide window.
const double settingsContentMaxWidth = 720;

/// Style for a settings [FilledButton] that is not its card's primary action:
/// in light it takes the secondary surface at the shared control height, so a
/// card shows at most one brand-filled button. Null in dark.
ButtonStyle? settingsSecondaryActionStyle(BuildContext context) =>
    AppleControlButtons.lightSecondary(context.licoColors)?.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(0, settingsControlHeight)),
      visualDensity: VisualDensity.standard,
    );

/// Shared row-label style across Settings cards: 13pt medium (`w500`) from the
/// active theme's interface face so row labels sit clearly beneath 15pt `w600`
/// card headers while harmonizing with 13pt controls on the right.
TextStyle? settingsRowTitleStyle(BuildContext context, {Color? color}) {
  final colors = context.licoColors;
  return Theme.of(context).textTheme.bodyMedium?.copyWith(
    color: color ?? colors.text,
    fontWeight: FontWeight.w500,
    height: 1.35,
  );
}

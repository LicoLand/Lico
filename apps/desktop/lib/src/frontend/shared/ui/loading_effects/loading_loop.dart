import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/appearance/appearance_visuals.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

/// Colors a loading style paints with.
///
/// A style that lands on a colored control has to stay visible there, so the
/// palette collapses to the control's own ink whenever one is given.
@immutable
class LoadingPalette {
  const LoadingPalette({
    required this.tones,
    required this.spark,
    required this.quiet,
    required this.crust,
    required this.crustDeep,
    required this.mono,
    this.onLight = false,
  });

  LoadingPalette.mono(Color ink)
    : this(
        tones: [
          ink,
          ink.withValues(alpha: ink.a * 0.68),
          ink.withValues(alpha: ink.a * 0.84),
        ],
        spark: ink,
        quiet: ink,
        crust: ink.withValues(alpha: ink.a * 0.46),
        crustDeep: ink.withValues(alpha: ink.a * 0.22),
        mono: true,
      );

  /// The whole theme palette, unless [color] or [controlInk] asks for one ink.
  factory LoadingPalette.of(BuildContext context, Color? color) {
    final colors = context.licoColors;
    final ink = color ?? controlInk(context);
    if (ink != null) return LoadingPalette.mono(ink);
    return colors.isDark
        ? LoadingPalette(
            tones: [
              colors.selectionInk,
              colors.primary,
              Color.lerp(colors.selectionInk, Colors.white, 0.45)!,
            ],
            spark: colors.primary,
            quiet: colors.textMuted,
            crust: Color.lerp(colors.primary, _caramel, 0.5)!,
            crustDeep: Color.lerp(colors.primary, _caramel, 0.95)!,
            mono: false,
          )
        : LoadingPalette(
            tones: [
              colors.primary,
              Color.lerp(colors.primary, Colors.white, 0.42)!,
              colors.selectionInk,
            ],
            spark: colors.selectionInk,
            quiet: colors.textMuted,
            crust: colors.accentBorder,
            crustDeep: Color.lerp(colors.accentBorder, colors.accent, 0.5)!,
            onLight: true,
            mono: false,
          );
  }

  /// The inherited ink when it is not one of the theme's reading inks, which
  /// means the indicator sits on a filled, tinted or disabled control.
  static Color? controlInk(BuildContext context) {
    final colors = context.licoColors;
    final inherited = DefaultTextStyle.of(context).style.color;
    final reading = {colors.text, colors.textSecondary, colors.textMuted};
    return reading.contains(inherited) ? null : inherited;
  }

  /// Baked wafer, for the themes that carry no wafer tone of their own.
  static const _caramel = Color(0xFF8A5A2B);

  /// Main, companion and emphatic tone.
  final List<Color> tones;

  /// The point of light: the brand gold on a dark ground, deep violet on a
  /// light one.
  final Color spark;

  /// For a mark that should state "working" without drawing the eye.
  final Color quiet;

  /// Wafer fill and the lines pressed into it.
  final Color crust;
  final Color crustDeep;

  /// Whether every color is one ink at different strengths.
  final bool mono;

  /// Whether the ground is light, where added light no longer shows.
  final bool onLight;

  @override
  bool operator ==(Object other) =>
      other is LoadingPalette &&
      other.mono == mono &&
      other.onLight == onLight &&
      other.spark == spark &&
      other.quiet == quiet &&
      other.crust == crust &&
      other.crustDeep == crustDeep &&
      listEquals(other.tones, tones);

  @override
  int get hashCode => Object.hash(
    mono,
    onLight,
    spark,
    quiet,
    crust,
    crustDeep,
    Object.hashAll(tones),
  );
}

/// A sweep whose tail starts at angle 0 bleeds its head color into the
/// antialiased pixels just before that angle, so arcs begin this far in.
const loadingSweepInset = 0.08;

/// One loading style: a pure function of the loop phase, the box and the
/// palette. Phase 0 and 1 must paint the same picture.
abstract class LoadingLoopPainter extends CustomPainter {
  LoadingLoopPainter(this.phase, this.palette) : super(repaint: phase);

  final Animation<double> phase;
  final LoadingPalette palette;

  @override
  bool shouldRepaint(LoadingLoopPainter oldDelegate) =>
      oldDelegate.runtimeType != runtimeType ||
      oldDelegate.phase != phase ||
      oldDelegate.palette != palette;
}

/// Everything a looping style declares: what paints it, how long one loop
/// takes, and the phase whose picture stands for it while it may not move.
@immutable
class LoadingLoopStyle {
  const LoadingLoopStyle({
    required this.painter,
    required this.period,
    this.restPhase = 0,
  });

  final LoadingLoopPainter Function(
    Animation<double> phase,
    LoadingPalette palette,
  )
  painter;
  final Duration period;
  final double restPhase;
}

/// Runs one [LoadingLoopStyle] while its subtree may animate, and holds its
/// rest phase otherwise, so a stopped style shows a finished picture instead
/// of whatever instant it was stopped at.
class LoadingLoop extends StatefulWidget {
  const LoadingLoop({super.key, required this.style, this.color});

  final LoadingLoopStyle style;
  final Color? color;

  @override
  State<LoadingLoop> createState() => _LoadingLoopState();
}

class _LoadingLoopState extends State<LoadingLoop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    value: widget.style.restPhase,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LoadingLoop oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.style != widget.style) _controller.stop();
    _sync();
  }

  void _sync() {
    if (!TickerMode.valuesOf(context).enabled ||
        MediaQuery.disableAnimationsOf(context)) {
      _controller
        ..stop()
        ..value = widget.style.restPhase;
      return;
    }
    final period = widget.style.period * context.appearanceVisuals.motionScale;
    if (_controller.isAnimating && _controller.duration == period) return;
    _controller
      ..duration = period
      ..value = widget.style.restPhase
      ..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: widget.style.painter(
      _controller,
      LoadingPalette.of(context, widget.color),
    ),
    size: Size.infinite,
  );
}

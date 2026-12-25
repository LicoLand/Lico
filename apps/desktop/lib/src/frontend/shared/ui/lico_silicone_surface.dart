import 'package:flutter/material.dart';

import 'package:licoup/src/frontend/appearance/appearance_visuals.dart';
import 'package:licoup/src/frontend/shared/ui/apple_control_metrics.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/theme_colors.dart';

/// Gives primary controls below it the thickness of the theme's material.
///
/// Two owners meet here. The layout style decides *whether* controls have
/// depth, by mounting this widget. The theme decides *what* they are made of,
/// through `component-finish`. A theme with no raised material leaves the
/// subtree flat.
///
/// The override travels through [Theme], so dialogs opened from the subtree
/// capture it like any other theme.
final class LicoRaisedControls extends StatefulWidget {
  const LicoRaisedControls({super.key, required this.child});

  final Widget child;

  @override
  State<LicoRaisedControls> createState() => _LicoRaisedControlsState();
}

final class _LicoRaisedControlsState extends State<LicoRaisedControls> {
  ThemeData? _raised;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    final visuals = context.appearanceVisuals;
    final colors = context.licoColors;
    _raised = visuals.siliconeFinish && !colors.isDark
        ? theme.copyWith(
            filledButtonTheme: FilledButtonThemeData(
              style: _siliconeButton(
                colors,
              ).merge(theme.filledButtonTheme.style),
            ),
            extensions: [
              for (final extension in theme.extensions.values)
                if (extension is AppearanceVisuals)
                  extension.copyWith(raisedControls: true)
                else
                  extension,
            ],
          )
        : null;
  }

  static ButtonStyle _siliconeButton(LicoThemeColors colors) {
    final radius = BorderRadius.circular(
      AppleControlMetrics.raisedControlCornerRadius,
    );
    return ButtonStyle(
      shape: WidgetStatePropertyAll(
        ContinuousRoundedBorder(borderRadius: radius),
      ),
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? colors.brandSurface
            : Colors.transparent,
      ),
      overlayColor: const WidgetStatePropertyAll(Colors.transparent),
      backgroundBuilder: (context, states, child) =>
          states.contains(WidgetState.disabled)
          ? child ?? const SizedBox.shrink()
          : LicoSiliconeSurface(
              borderRadius: radius,
              hovered: states.contains(WidgetState.hovered),
              pressed: states.contains(WidgetState.pressed),
              child: child,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final raised = _raised;
    // The Theme stays mounted when nothing is raised, so switching the
    // appearance never remounts the shell's panes.
    return Theme(data: raised ?? Theme.of(context), child: widget.child);
  }
}

/// A matte silicone key in the brand color: lit from above, resting on a soft
/// violet shadow. Pressing squeezes it and tucks the shadow in; releasing lets
/// it spring back.
final class LicoSiliconeSurface extends StatelessWidget {
  const LicoSiliconeSurface({
    super.key,
    required this.borderRadius,
    this.hovered = false,
    this.pressed = false,
    this.child,
  });

  static const double _pressedScale = 0.965;
  static const Duration _squeeze = Duration(milliseconds: 70);
  static const Curve _rebound = Cubic(0.3, 1.6, 0.55, 1);

  final BorderRadius borderRadius;
  final bool hovered;
  final bool pressed;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    final still = MediaQuery.disableAnimationsOf(context);
    final duration = context.motion(pressed ? _squeeze : LicoMotion.medium);
    return AnimatedScale(
      scale: pressed && !still ? _pressedScale : 1,
      duration: duration,
      curve: pressed ? LicoMotion.standard : _rebound,
      child: TweenAnimationBuilder<_SiliconePose>(
        tween: _SiliconePoseTween(
          end: _SiliconePose(
            press: pressed ? 1 : 0,
            lift: hovered && !pressed ? 1 : 0,
          ),
        ),
        duration: duration,
        curve: LicoMotion.standard,
        builder: (context, pose, child) => CustomPaint(
          painter: _SiliconePainter(
            pose: pose,
            borderRadius: borderRadius,
            brand: colors.primary,
            brandStrong: colors.primaryStrong,
          ),
          child: child,
        ),
        child: child,
      ),
    );
  }
}

@immutable
final class _SiliconePose {
  const _SiliconePose({required this.press, required this.lift});

  final double press;
  final double lift;

  @override
  bool operator ==(Object other) =>
      other is _SiliconePose && other.press == press && other.lift == lift;

  @override
  int get hashCode => Object.hash(press, lift);
}

final class _SiliconePoseTween extends Tween<_SiliconePose> {
  _SiliconePoseTween({required super.end});

  @override
  _SiliconePose lerp(double t) => _SiliconePose(
    press: begin!.press + (end!.press - begin!.press) * t,
    lift: begin!.lift + (end!.lift - begin!.lift) * t,
  );
}

final class _SiliconePainter extends CustomPainter {
  const _SiliconePainter({
    required this.pose,
    required this.borderRadius,
    required this.brand,
    required this.brandStrong,
  });

  final _SiliconePose pose;
  final BorderRadius borderRadius;
  final Color brand;
  final Color brandStrong;

  double _mix(double rest, double pressed) =>
      rest + (pressed - rest) * pose.press;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final body = borderRadius.toRRect(rect);
    final shade = Color.lerp(brandStrong, Colors.black, 0.35)!;

    canvas
      ..drawRRect(
        body
            .shift(Offset(0, _mix(6 + 3 * pose.lift, 1)))
            .deflate(_mix(4 + pose.lift, 0)),
        Paint()
          ..color = brand.withValues(alpha: _mix(0.46 + 0.1 * pose.lift, 0.2))
          ..maskFilter = MaskFilter.blur(
            BlurStyle.normal,
            _mix(7 + 2 * pose.lift, 1.5),
          ),
      )
      ..drawRRect(
        body.shift(const Offset(0, 1)),
        Paint()
          ..color = shade.withValues(alpha: 0.14)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 0.8),
      )
      ..save()
      ..clipRRect(body)
      ..drawRect(
        rect,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            // The highlight ends above the label band, which keeps white
            // text at 4.5:1 or better.
            stops: const [0, 0.24, 0.62, 1],
            colors: [
              _bodyColor(restWhite: 0.22, pressedStrong: 0.56),
              _bodyColor(restWhite: 0.03, pressedStrong: 0.48),
              _bodyColor(restWhite: 0, pressedStrong: 0.40),
              Color.lerp(brand, brandStrong, _mix(0.42, 0.32))!,
            ],
          ).createShader(rect),
      );
    // Inner light: each crescent is what a shifted copy of the body leaves
    // uncovered along one edge, so it follows the corners.
    _crescent(
      canvas,
      body,
      dy: 2 + 0.5 * pose.lift,
      blur: 1,
      color: Colors.white.withValues(alpha: _mix(0.36 + 0.14 * pose.lift, 0)),
    );
    _crescent(
      canvas,
      body,
      dy: -3,
      blur: 2.5,
      color: shade.withValues(alpha: _mix(0.30, 0)),
    );
    _crescent(
      canvas,
      body,
      dy: 3,
      blur: 2.5,
      color: shade.withValues(alpha: _mix(0, 0.42)),
    );
    canvas.restore();
  }

  Color _bodyColor({
    required double restWhite,
    required double pressedStrong,
  }) => Color.lerp(
    Color.lerp(brand, Colors.white, restWhite),
    Color.lerp(brand, brandStrong, pressedStrong),
    pose.press,
  )!;

  void _crescent(
    Canvas canvas,
    RRect body, {
    required double dy,
    required double blur,
    required Color color,
  }) {
    if (color.a == 0) return;
    canvas.drawPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(body.outerRect.inflate(12))
        ..addRRect(body.shift(Offset(0, dy))),
      Paint()
        ..color = color
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur),
    );
  }

  @override
  bool shouldRepaint(_SiliconePainter old) =>
      old.pose != pose ||
      old.borderRadius != borderRadius ||
      old.brand != brand ||
      old.brandStrong != brandStrong;
}

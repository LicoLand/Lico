import 'package:flutter/widgets.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';

/// The small round status mark beside a name or a task. A live one breathes;
/// a settled one, or any under reduced motion, stays solid.
final class LicoStatusDot extends StatelessWidget {
  const LicoStatusDot({
    super.key,
    required this.color,
    this.size = 6,
    this.pulsing = false,
  });

  final Color color;
  final double size;
  final bool pulsing;

  @override
  Widget build(BuildContext context) => LicoPulse(
    active: pulsing,
    child: SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    ),
  );
}

/// The one breathing rhythm every live mark shares, so several of them on
/// screen read as one calm signal.
final class LicoPulse extends StatefulWidget {
  const LicoPulse({super.key, this.active = true, required this.child});

  final bool active;
  final Widget child;

  @override
  State<LicoPulse> createState() => _LicoPulseState();
}

final class _LicoPulseState extends State<LicoPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: LicoMotion.loopLong,
  );
  late final Animation<double> _opacity = _breath
      .drive(CurveTween(curve: Curves.easeInOut))
      .drive(Tween(begin: 1, end: 0.4));

  bool get _moving => widget.active && context.allowsAmbientMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(LicoPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (!_moving) {
      _breath
        ..stop()
        ..value = 0;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_moving) return widget.child;
    // The breath never ends, so it keeps its repaint to itself instead of
    // invalidating the list or panel it sits in.
    return RepaintBoundary(
      child: FadeTransition(opacity: _opacity, child: widget.child),
    );
  }
}

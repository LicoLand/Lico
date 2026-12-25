import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Lets a light travel across its child's own ink for as long as [light]
/// runs.
///
/// Endless loops must only repaint. `AnimatedBuilder` and the rotation and
/// scale transitions rebuild on every tick, and a rebuild below a
/// `LayoutBuilder` schedules that builder's layout, which repaints the whole
/// page it holds sixty times a second. This one listens from the render tree
/// and repaints inside its own boundary.
final class LicoLightSweep extends StatelessWidget {
  const LicoLightSweep({
    super.key,
    required this.light,
    required this.shader,
    required this.child,
  });

  final Animation<double> light;
  final Shader Function(Rect bounds, double light) shader;
  final Widget child;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: _LightSweep(light: light, shader: shader, child: child),
  );
}

final class _LightSweep extends SingleChildRenderObjectWidget {
  const _LightSweep({
    required this.light,
    required this.shader,
    required super.child,
  });

  final Animation<double> light;
  final Shader Function(Rect bounds, double light) shader;

  Shader _shaderNow(Rect bounds) => shader(bounds, light.value);

  @override
  _RenderLightSweep createRenderObject(BuildContext context) =>
      _RenderLightSweep(light: light, shaderCallback: _shaderNow);

  @override
  void updateRenderObject(BuildContext context, _RenderLightSweep object) {
    object
      ..light = light
      ..shaderCallback = _shaderNow;
  }
}

final class _RenderLightSweep extends RenderShaderMask {
  _RenderLightSweep({
    required Animation<double> light,
    required super.shaderCallback,
  }) : _light = light,
       super(blendMode: BlendMode.srcIn);

  Animation<double> _light;
  set light(Animation<double> value) {
    if (identical(value, _light)) return;
    if (attached) {
      _light.removeListener(markNeedsPaint);
      value.addListener(markNeedsPaint);
    }
    _light = value;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _light.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _light.removeListener(markNeedsPaint);
    super.detach();
  }
}

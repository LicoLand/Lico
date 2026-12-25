import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_content_spacing.dart';
import 'package:licoup/src/frontend/shared/ui/lico_radius.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

/// `#RRGGBB`.
String colorHex(Color color) =>
    '#${(color.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}';

/// Picks any opaque color: a field of saturation and brightness, a strip of
/// hues, and the same color as editable text.
///
/// The field and the strip can be dragged, or focused and moved with the arrow
/// keys.
final class LicoColorPicker extends StatefulWidget {
  const LicoColorPicker({
    super.key,
    required this.color,
    required this.onChanged,
    required this.shadeLabel,
    required this.hueLabel,
    required this.hexLabel,
  });

  final Color color;

  /// Called for every color passed on the way to the final one.
  final ValueChanged<Color> onChanged;
  final String shadeLabel;
  final String hueLabel;
  final String hexLabel;

  @override
  State<LicoColorPicker> createState() => _LicoColorPickerState();
}

final class _LicoColorPickerState extends State<LicoColorPicker> {
  // Kept as chosen: grey and black have no hue of their own to read back.
  late HSVColor _value = HSVColor.fromColor(widget.color);
  late final _hex = TextEditingController(text: colorHex(widget.color));
  final _hexFocus = FocusNode();
  late Color _reported = widget.color;

  @override
  void didUpdateWidget(LicoColorPicker old) {
    super.didUpdateWidget(old);
    if (widget.color == old.color || widget.color == _reported) return;
    _reported = widget.color;
    _value = HSVColor.fromColor(widget.color);
    _hex.text = colorHex(widget.color);
  }

  @override
  void dispose() {
    _hex.dispose();
    _hexFocus.dispose();
    super.dispose();
  }

  void _change(HSVColor value, {bool typed = false}) {
    setState(() => _value = value);
    _reported = value.toColor();
    if (!typed) _hex.text = colorHex(_reported);
    widget.onChanged(_reported);
  }

  void _type(String text) {
    final digits = text.replaceAll('#', '').trim();
    if (digits.length != 6) return;
    final rgb = int.tryParse(digits, radix: 16);
    if (rgb == null) return;
    _change(HSVColor.fromColor(Color(0xFF000000 | rgb)), typed: true);
  }

  HSVColor _shadeAt(Offset at) =>
      _value.withSaturation(at.dx).withValue(1 - at.dy);

  /// A full turn is the same red again, which reads back as 0.
  HSVColor _hueAt(Offset at) =>
      _value.withHue((at.dx * 360).clamp(0, 359.9).toDouble());

  @override
  Widget build(BuildContext context) {
    final hue = _value.hue / 360;
    final pure = HSVColor.fromAHSV(1, _value.hue, 1, 1).toColor();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 132,
          child: _DragField(
            key: const Key('color-picker-shade'),
            label: widget.shadeLabel,
            describe: (at) => colorHex(_shadeAt(at).toColor()),
            position: Offset(_value.saturation, 1 - _value.value),
            thumb: _value.toColor(),
            radius: LicoRadius.chip,
            gradients: [
              LinearGradient(colors: [Colors.white, pure]),
              const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x00000000), Color(0xFF000000)],
              ),
            ],
            onChanged: (at) => _change(_shadeAt(at)),
          ),
        ),
        const SizedBox(height: LicoContentSpacing.item),
        Row(
          children: [
            Expanded(
              child: SizedBox(
                height: 16,
                child: _DragField(
                  key: const Key('color-picker-hue'),
                  label: widget.hueLabel,
                  describe: (at) => '${_hueAt(at).hue.round()}°',
                  horizontal: true,
                  position: Offset(hue, 0.5),
                  thumb: pure,
                  radius: LicoRadius.chip,
                  gradients: [
                    LinearGradient(
                      colors: [
                        for (var stop = 0; stop <= 6; stop++)
                          HSVColor.fromAHSV(1, stop * 60 % 360, 1, 1).toColor(),
                      ],
                    ),
                  ],
                  onChanged: (at) => _change(_hueAt(at)),
                ),
              ),
            ),
            const SizedBox(width: LicoContentSpacing.item),
            SizedBox(
              width: 116,
              child: TextField(
                key: const Key('color-picker-hex'),
                controller: _hex,
                focusNode: _hexFocus,
                autocorrect: false,
                enableSuggestions: false,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp('[#0-9a-fA-F]')),
                  LengthLimitingTextInputFormatter(7),
                ],
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
                decoration: InputDecoration(
                  isDense: true,
                  labelText: widget.hexLabel,
                ),
                onChanged: _type,
                onEditingComplete: () {
                  _hex.text = colorHex(_value.toColor());
                  _hexFocus.unfocus();
                },
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A gradient with a handle on it. [position] and the reported offsets are
/// fractions of its size.
final class _DragField extends StatefulWidget {
  const _DragField({
    super.key,
    required this.label,
    required this.describe,
    required this.position,
    required this.thumb,
    required this.radius,
    required this.gradients,
    required this.onChanged,
    this.horizontal = false,
  });

  final String label;

  /// What a position stands for, in words.
  final String Function(Offset at) describe;
  final Offset position;
  final Color thumb;
  final double radius;
  final List<Gradient> gradients;
  final ValueChanged<Offset> onChanged;

  /// Whether only the horizontal position means anything.
  final bool horizontal;

  @override
  State<_DragField> createState() => _DragFieldState();
}

final class _DragFieldState extends State<_DragField> {
  static const _step = 0.02;

  final _focus = FocusNode();
  bool _focused = false;

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  Offset _within(Offset at) => Offset(
    at.dx.clamp(0.0, 1.0),
    widget.horizontal ? 0.5 : at.dy.clamp(0.0, 1.0),
  );

  void _report(Offset at) => widget.onChanged(_within(at));

  void _point(Offset local) {
    final size = context.size!;
    _focus.requestFocus();
    _report(Offset(local.dx / size.width, local.dy / size.height));
  }

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final by = switch (event.logicalKey) {
      LogicalKeyboardKey.arrowLeft => const Offset(-_step, 0),
      LogicalKeyboardKey.arrowRight => const Offset(_step, 0),
      LogicalKeyboardKey.arrowUp when !widget.horizontal => const Offset(
        0,
        -_step,
      ),
      LogicalKeyboardKey.arrowDown when !widget.horizontal => const Offset(
        0,
        _step,
      ),
      _ => null,
    };
    if (by == null) return KeyEventResult.ignored;
    _report(widget.position + by);
    return KeyEventResult.handled;
  }

  Offset _beside(double by) => _within(widget.position + Offset(by, 0));

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    return Semantics(
      slider: true,
      label: widget.label,
      value: widget.describe(widget.position),
      increasedValue: widget.describe(_beside(_step)),
      decreasedValue: widget.describe(_beside(-_step)),
      onIncrease: () => _report(_beside(_step)),
      onDecrease: () => _report(_beside(-_step)),
      child: Focus(
        focusNode: _focus,
        onKeyEvent: _key,
        onFocusChange: (value) => setState(() => _focused = value),
        child: MouseRegion(
          cursor: SystemMouseCursors.precise,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onPanDown: (details) => _point(details.localPosition),
            onPanUpdate: (details) => _point(details.localPosition),
            child: CustomPaint(
              painter: _DragFieldPainter(
                position: widget.position,
                thumb: widget.thumb,
                radius: widget.radius,
                gradients: widget.gradients,
                rim: _focused ? colors.selectionInk : colors.line,
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
  }
}

final class _DragFieldPainter extends CustomPainter {
  const _DragFieldPainter({
    required this.position,
    required this.thumb,
    required this.radius,
    required this.gradients,
    required this.rim,
  });

  static const _thumbRadius = 9.0;

  final Offset position;
  final Color thumb;
  final double radius;
  final List<Gradient> gradients;
  final Color rim;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    for (final gradient in gradients) {
      canvas.drawRRect(shape, Paint()..shader = gradient.createShader(rect));
    }
    canvas.drawRRect(
      shape.deflate(0.5),
      Paint()
        ..style = PaintingStyle.stroke
        ..color = rim,
    );
    final center = Offset(position.dx * size.width, position.dy * size.height);
    canvas
      ..drawCircle(
        center.translate(0, 1),
        _thumbRadius + 0.5,
        Paint()
          ..color = const Color(0x55000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2),
      )
      ..drawCircle(center, _thumbRadius, Paint()..color = Colors.white)
      ..drawCircle(center, _thumbRadius - 2.5, Paint()..color = thumb);
  }

  @override
  bool shouldRepaint(_DragFieldPainter old) =>
      old.position != position ||
      old.thumb != thumb ||
      old.rim != rim ||
      old.gradients.first != gradients.first;
}

/// A round sample of one color, chosen by pressing it.
final class LicoColorSwatch extends StatefulWidget {
  const LicoColorSwatch({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
    this.color,
    this.gradient,
    this.child,
  });

  static const double size = 36;

  final String label;
  final bool selected;
  final VoidCallback onPressed;
  final Color? color;
  final Gradient? gradient;
  final Widget? child;

  @override
  State<LicoColorSwatch> createState() => _LicoColorSwatchState();
}

final class _LicoColorSwatchState extends State<LicoColorSwatch> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.licoColors;
    return Semantics(
      button: true,
      inMutuallyExclusiveGroup: true,
      selected: widget.selected,
      label: widget.label,
      onTap: widget.onPressed,
      child: Tooltip(
        message: widget.label,
        excludeFromSemantics: true,
        child: FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (value) => setState(() => _hovered = value),
          onShowFocusHighlight: (value) => setState(() => _focused = value),
          actions: {
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onPressed();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: widget.onPressed,
            child: SizedBox.square(
              dimension: LicoColorSwatch.size,
              child: DecoratedBox(
                decoration: continuousHairlineDecoration(
                  stroke: widget.selected || _focused
                      ? colors.selectionInk
                      : Colors.transparent,
                  strokeWidth: 2,
                  borderRadius: BorderRadius.circular(LicoColorSwatch.size),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: widget.color,
                      gradient: widget.gradient,
                      border: Border.all(
                        color: _hovered ? colors.lineStrong : colors.line,
                      ),
                    ),
                    child: Center(child: widget.child),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

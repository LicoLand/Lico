import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/frontend/features/settings/ui/settings_control_metrics.dart';
import 'package:licoup/src/frontend/shared/ui/lico_icon_button.dart';
import 'package:licoup/src/frontend/shared/ui/lico_silicone_surface.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

const _boundary = Key('capture');

Widget _host(
  Widget child, {
  bool raised = true,
  bool reduceMotion = false,
  String presetId = AppearancePresetIds.taroWaffle,
  Brightness brightness = Brightness.light,
}) => MaterialApp(
  theme: buildLicoTheme(presetId: presetId, platformBrightness: brightness),
  builder: (context, child) => MediaQuery(
    data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
    child: child!,
  ),
  home: Scaffold(
    body: Center(child: raised ? LicoRaisedControls(child: child) : child),
  ),
);

Widget _primary({VoidCallback? onPressed}) =>
    FilledButton(onPressed: onPressed, child: const Text('Save'));

double _channel(int value) {
  final c = value / 255;
  return c <= 0.04045
      ? c / 12.92
      : math.pow((c + 0.055) / 1.055, 2.4).toDouble();
}

/// Lowest contrast of white over every pixel of [band].
Future<double> _worstWhiteContrast(WidgetTester tester, Rect band) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(
    find.byKey(_boundary),
  );
  late final double worst;
  await tester.runAsync(() async {
    final image = await boundary.toImage();
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    var lowest = double.infinity;
    for (var y = band.top.floor(); y < band.bottom; y++) {
      for (var x = band.left.floor(); x < band.right; x++) {
        final i = (y * image.width + x) * 4;
        final luminance =
            0.2126 * _channel(bytes.getUint8(i)) +
            0.7152 * _channel(bytes.getUint8(i + 1)) +
            0.0722 * _channel(bytes.getUint8(i + 2));
        lowest = math.min(lowest, 1.05 / (luminance + 0.05));
      }
    }
    image.dispose();
    worst = lowest;
  });
  return worst;
}

void main() {
  testWidgets('primary controls are silicone only where the layout raises', (
    tester,
  ) async {
    final controls = Column(
      children: [
        _primary(onPressed: () {}),
        LicoIconButton(
          icon: const Icon(Icons.arrow_upward_rounded),
          tooltip: 'Send',
          tone: LicoIconButtonTone.brand,
          onPressed: () {},
        ),
      ],
    );
    await tester.pumpWidget(_host(controls));
    expect(find.byType(LicoSiliconeSurface), findsNWidgets(2));

    await tester.pumpWidget(_host(controls, raised: false));
    await tester.pumpAndSettle();
    expect(find.byType(LicoSiliconeSurface), findsNothing);
  });

  testWidgets('dark themes keep their own material', (tester) async {
    await tester.pumpWidget(
      _host(
        _primary(onPressed: () {}),
        presetId: AppearancePresetIds.starlitGold,
        brightness: Brightness.dark,
      ),
    );
    expect(find.byType(LicoSiliconeSurface), findsNothing);
  });

  testWidgets('secondary and disabled actions stay flat beside silicone', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            Builder(
              builder: (context) => FilledButton(
                style: settingsSecondaryActionStyle(context),
                onPressed: () {},
                child: const Text('Export'),
              ),
            ),
            OutlinedButton(onPressed: () {}, child: const Text('Outline')),
            TextButton(onPressed: () {}, child: const Text('Cancel')),
            _primary(),
          ],
        ),
      ),
    );
    expect(find.byType(LicoSiliconeSurface), findsNothing);
  });

  testWidgets('a dialog opened from raised content inherits the material', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (context) =>
                  AlertDialog(actions: [_primary(onPressed: () {})]),
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    expect(find.byType(LicoSiliconeSurface), findsNothing);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(LicoSiliconeSurface), findsOneWidget);
  });

  for (final reduceMotion in [false, true]) {
    testWidgets('pressing ${reduceMotion ? 'holds still' : 'squeezes'} '
        'with reduceMotion=$reduceMotion', (tester) async {
      await tester.pumpWidget(
        _host(_primary(onPressed: () {}), reduceMotion: reduceMotion),
      );
      double scale() =>
          tester.widget<AnimatedScale>(find.byType(AnimatedScale)).scale;
      expect(scale(), 1);

      final press = await tester.startGesture(
        tester.getCenter(find.text('Save')),
      );
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(), reduceMotion ? 1 : lessThan(1));
      await press.up();
      await tester.pumpAndSettle();
      expect(scale(), 1);
    });
  }

  for (final pose in ['rest', 'hovered', 'pressed']) {
    testWidgets('white labels stay readable on silicone ($pose)', (
      tester,
    ) async {
      const size = Size(96, 36);
      await tester.pumpWidget(
        _host(
          RepaintBoundary(
            key: _boundary,
            child: SizedBox.fromSize(
              size: size,
              child: LicoSiliconeSurface(
                borderRadius: BorderRadius.circular(10),
                hovered: pose == 'hovered',
                pressed: pose == 'pressed',
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // The band a 14 px label and an 18 px glyph occupy in a 36 px control.
      final band = Rect.fromCenter(
        center: size.center(Offset.zero),
        width: 72,
        height: 18,
      );
      expect(
        await _worstWhiteContrast(tester, band),
        greaterThanOrEqualTo(4.5),
      );
    });
  }
}

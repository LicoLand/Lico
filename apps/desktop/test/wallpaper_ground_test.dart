import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/contracts/presentation/wallpaper_video.dart';
import 'package:licoup/src/frontend/shared/client_platform_ports.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_ground.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_wash.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

ThemeData _theme(Brightness brightness) => buildLicoTheme(
  presetId: AppearancePresetIds.defaultSystem,
  platformBrightness: brightness,
);

double _contrast(Color ink, Color ground) {
  final (a, b) = (ink.computeLuminance(), ground.computeLuminance());
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

final class _Session implements WallpaperVideoSession {
  final List<String> calls = [];

  @override
  int get textureId => 7;
  @override
  double get width => 640;
  @override
  double get height => 360;
  @override
  Future<void> setPlaying(bool playing) async =>
      calls.add(playing ? 'play' : 'pause');
  @override
  Future<void> close() async => calls.add('close');
}

const _video = ImportedWallpaper(
  id: '${WallpaperIds.importedPrefix}sea',
  name: 'Sea',
  kind: WallpaperKind.video,
  animated: true,
  path: 'missing/sea.mov',
  stillPath: 'missing/sea.still',
  tones: [0x203040],
);

void main() {
  for (final brightness in Brightness.values) {
    final colors = _theme(brightness).extension<LicoThemeColors>()!;

    test('text reads on any wallpaper under the ${brightness.name} theme', () {
      final random = math.Random(20260731);
      for (var picture = 0; picture < 400; picture++) {
        final tones = [
          for (var i = 0; i < 6; i++)
            HSVColor.fromAHSV(
              1,
              random.nextDouble() * 360,
              random.nextDouble(),
              random.nextDouble(),
            ).toColor(),
        ];
        final wash = LicoWallpaperWash.of(colors, tones);
        for (final tone in tones) {
          final seen = wash.apply(tone);
          expect(
            _contrast(colors.textSecondary, seen),
            greaterThanOrEqualTo(4.5),
          );
          expect(_contrast(colors.textMuted, seen), greaterThanOrEqualTo(3));
        }
      }
    });

    test(
      'text reads on any plain color under the ${brightness.name} theme',
      () {
        final random = math.Random(20261225);
        for (var i = 0; i < 400; i++) {
          final chosen = HSLColor.fromAHSL(
            1,
            random.nextDouble() * 360,
            random.nextDouble(),
            random.nextDouble(),
          );
          final shown = readableGround(colors, chosen.toColor());
          expect(
            _contrast(colors.textSecondary, shown),
            greaterThanOrEqualTo(4.5),
          );
          expect(_contrast(colors.textMuted, shown), greaterThanOrEqualTo(3));
        }
        expect(readableGround(colors, colors.background), colors.background);
        final hue = HSLColor.fromColor(
          readableGround(colors, const Color(0xFF7FA98A)),
        ).hue;
        expect(
          hue,
          closeTo(HSLColor.fromColor(const Color(0xFF7FA98A)).hue, 4),
        );
      },
    );

    test('a wallpaper close to the ${brightness.name} ground stays vivid', () {
      final near = LicoWallpaperWash.of(colors, [colors.background]);
      final far = LicoWallpaperWash.of(colors, [
        colors.isDark ? Colors.white : Colors.black,
      ]);
      expect(near.veil, lessThan(0.25));
      expect(far.veil, greaterThan(near.veil));
    });
  }

  group('video', () {
    late _Session session;
    late List<String> opened;

    setUp(() {
      session = _Session();
      opened = [];
      ClientPlatformPorts.openWallpaperVideo = (path) async {
        opened.add(path);
        return session;
      };
      addTearDown(
        () => ClientPlatformPorts.openWallpaperVideo = (_) async => null,
      );
    });

    Future<void> pump(WidgetTester tester, {bool reduced = false}) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: _theme(Brightness.light),
          themeAnimationDuration: Duration.zero,
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: reduced),
            child: const LicoWallpaperGround(wallpaper: _video),
          ),
        ),
      );
      await tester.pump();
    }

    testWidgets('plays, and closes with the ground', (tester) async {
      await pump(tester);
      expect(opened, [_video.path]);
      expect(session.calls, ['play']);
      expect(find.byType(Texture), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(session.calls, ['play', 'close']);
    });

    testWidgets('holds while the window is hidden', (tester) async {
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      await pump(tester);
      // Losing focus is not being hidden: the window may still be in view.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(session.calls, ['play']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(session.calls, ['play', 'pause']);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      expect(session.calls, ['play', 'pause', 'play']);
    });

    testWidgets('reduced motion shows the still and opens nothing', (
      tester,
    ) async {
      await pump(tester, reduced: true);
      expect(opened, isEmpty);
      expect(find.byType(Texture), findsNothing);

      await pump(tester);
      expect(find.byType(Texture), findsOneWidget);
      await pump(tester, reduced: true);
      expect(find.byType(Texture), findsNothing);
      expect(session.calls, ['play', 'pause']);
      expect(opened, hasLength(1));
    });

    testWidgets('a ground gone before the video opened releases it', (
      tester,
    ) async {
      final pending = Completer<WallpaperVideoSession?>();
      ClientPlatformPorts.openWallpaperVideo = (_) => pending.future;
      await pump(tester);
      await tester.pumpWidget(const SizedBox());
      pending.complete(session);
      await tester.pump();
      expect(session.calls, ['close']);
    });

    testWidgets('a host that cannot play keeps the still', (tester) async {
      ClientPlatformPorts.openWallpaperVideo = (_) async => null;
      await pump(tester);
      expect(find.byType(LicoWallpaperPicture), findsOneWidget);
      expect(find.byType(Texture), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}

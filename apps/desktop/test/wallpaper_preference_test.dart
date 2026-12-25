import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/contracts/presentation/layout_profile.dart';
import 'package:licoup/src/contracts/presentation/presentation_preferences.dart';
import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/frontend/appearance/appearance_projection_adapter.dart';
import 'package:licoup/src/frontend/shared/ui/lico_ambient_layer.dart';
import 'package:licoup/src/frontend/shared/ui/lico_waffle_ground.dart';
import 'package:licoup/src/frontend/shared/ui/lico_wallpaper_scope.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/platform/presentation/file_presentation_preferences_repository.dart';
import 'package:licoup/src/platform/storage/portable_data_root.dart';
import 'package:licoup/src/presentation/appearance/appearance_projection.dart';

final _fallback = PresentationPreferences(
  layoutProfileId: LayoutProfileId.parse('dashboard'),
  appearancePresetId: AppearancePresetIds.defaultSystem,
  localePreference: 'system',
);

final _theme = AppearanceProjection(
  presetId: AppearancePresetIds.defaultSystem,
  presets: [
    for (final preset in builtInAppearancePresetConfigs)
      AppearancePresetProjection(
        id: preset.id,
        label: preset.labelFor(),
        modeId: preset.mode.id,
        tokens: [
          for (final token in preset.tokens.entries)
            AppearanceTokenProjection(name: token.key, value: token.value),
        ],
      ),
  ],
);

const _imported = ImportedWallpaper(
  id: '${WallpaperIds.importedPrefix}one',
  name: 'One',
  animated: false,
  path: 'missing.png',
  stillPath: 'missing.png',
  tones: [0x336699],
);

void main() {
  test('the wallpaper choice survives a reopen and other writes', () async {
    final root = await Directory.systemTemp.createTemp('licoup-wallpaper-');
    addTearDown(() => root.delete(recursive: true));
    final data = PortableDataRoot(dataDirectoryOverride: root);
    FilePresentationPreferencesRepository open() =>
        FilePresentationPreferencesRepository(
          portableData: data,
          fallback: _fallback,
        );

    expect((await open().load()).preferences.wallpaperId, WallpaperIds.theme);
    await open().setWallpaper(WallpaperIds.none);
    await open().setLocalePreference('zh');
    expect((await open().load()).preferences.wallpaperId, WallpaperIds.none);
  });

  test('a wallpaper from a newer client is kept', () {
    final stored = PresentationPreferences.fromJson({
      ..._fallback.toJson(),
      'wallpaperId': 'dev.example/aurora',
    }, fallback: _fallback);
    final rewritten =
        jsonDecode(jsonEncode(stored.copyWith(localePreference: 'zh')))
            as Map<String, Object?>;
    expect(rewritten['wallpaperId'], 'dev.example/aurora');
  });

  test('an unset or malformed wallpaper follows the theme', () {
    expect(_fallback.toJson(), isNot(contains('wallpaperId')));
    for (final value in [null, 7, '  ']) {
      final stored = PresentationPreferences.fromJson({
        ..._fallback.toJson(),
        'wallpaperId': value,
      }, fallback: _fallback);
      expect(stored.wallpaperId, WallpaperIds.theme);
    }
  });

  test('a plain color is named by its value', () {
    expect(WallpaperIds.color(0x0A0B0C), 'color/#0A0B0C');
    expect(WallpaperIds.colorOf('color/#0a0B0c'), 0x0A0B0C);
    for (final malformed in [
      'color/',
      'color/#FFF',
      'color/#GGGGGG',
      '#FFFFFF',
    ]) {
      expect(WallpaperIds.colorOf(malformed), isNull, reason: malformed);
    }
  });

  for (final (brightness, effect) in [
    (Brightness.light, LicoAmbientEffect.waffle),
    (Brightness.dark, LicoAmbientEffect.starfield),
  ]) {
    testWidgets(
      'the ${brightness.name} theme paints its ground unless replaced',
      (tester) async {
        for (final (id, imported, expected) in [
          (WallpaperIds.theme, null, effect),
          (WallpaperIds.none, null, LicoAmbientEffect.none),
          (WallpaperIds.color(0x2F6B4F), null, LicoAmbientEffect.none),
          (_imported.id, _imported, LicoAmbientEffect.none),
          // The file is gone, or a newer client chose something this one lacks.
          (_imported.id, null, effect),
          ('dev.example/aurora', null, effect),
          ('color/green', null, effect),
        ]) {
          late LicoAmbientEffect painted;
          await tester.pumpWidget(
            MaterialApp(
              theme: buildAppearanceTheme(
                _theme,
                platformBrightness: brightness,
              ),
              themeAnimationDuration: Duration.zero,
              home: LicoWallpaperScope(
                wallpaperId: id,
                imported: imported,
                child: Stack(
                  children: [
                    Builder(
                      builder: (context) {
                        painted = LicoWallpaperScope.ambientEffectOf(context);
                        return const SizedBox.shrink();
                      },
                    ),
                    const Positioned.fill(child: LicoAmbientLayer()),
                  ],
                ),
              ),
            ),
          );
          expect(painted, expected, reason: '$id, file present: $imported');
          expect(
            find.byType(LicoWaffleGround),
            expected == LicoAmbientEffect.waffle
                ? findsOneWidget
                : findsNothing,
          );
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/presentation/wallpaper_preference.dart';
import 'package:licoup/src/frontend/features/settings/ui/wallpaper_selector.dart';
import 'package:licoup/src/frontend/shared/ui/lico_color_picker.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_motion.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';
import 'package:licoup/src/presentation/settings/settings_effect.dart';
import 'package:licoup/src/presentation/settings/settings_intent.dart';

import 'fixtures/settings_binding_fixture.dart';
import 'layout/fixtures/layout_destination_presentation_fixture.dart';

const _sea = ImportedWallpaper(
  id: '${WallpaperIds.importedPrefix}sea',
  name: 'Sea',
  kind: WallpaperKind.video,
  animated: true,
  path: 'missing/sea.mov',
  stillPath: 'missing/sea.still',
  tones: [0x203040],
);

const _hill = ImportedWallpaper(
  id: '${WallpaperIds.importedPrefix}hill',
  name: 'Hill',
  kind: WallpaperKind.image,
  animated: false,
  path: 'missing/hill.png',
  stillPath: 'missing/hill.png',
  tones: [0x506040],
);

void main() {
  late RecordingSettingsIntents intents;
  late RecordingSettingsEffects effects;
  late List<String> offered;
  String? picked;

  setUp(() {
    intents = RecordingSettingsIntents();
    effects = RecordingSettingsEffects();
    addTearDown(effects.dispose);
    offered = [];
    picked = '/pictures/new.png';
  });

  Finder tile(String id) => find.byKey(Key('settings-wallpaper-$id'));
  final import = find.byKey(const Key('settings-wallpaper-import'));
  final sources = {
    for (final name in ['theme', 'color', 'custom']) name: tile('source-$name'),
  };
  final green = WallpaperIds.color(0x2F6B4F);
  String sent() => (intents.values.last as SetWallpaperPreference).id;

  Future<void> pump(
    WidgetTester tester, {
    String selected = WallpaperIds.theme,
    List<ImportedWallpaper> wallpapers = const [_sea],
    bool canImport = true,
    TargetPlatform platform = TargetPlatform.macOS,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: buildLicoTheme().copyWith(platform: platform),
      home: Scaffold(
        body: FixtureLayoutPresentationScope(
          child: WallpaperSelector(
            binding: settingsBindingFixture(
              source: SettingsProjectionFixture(settingsProjectionFixture()),
              intents: intents,
              effects: effects,
            ),
            selectedId: selected,
            wallpapers: wallpapers,
            canImport: canImport,
            pickFile: (extensions, label) async {
              offered = extensions;
              return picked;
            },
          ),
        ),
      ),
    ),
  );

  testWidgets('theme, color and custom stand side by side', (tester) async {
    final semantics = tester.ensureSemantics();
    for (final (stored, selected) in [
      (WallpaperIds.theme, 'Match theme'),
      (WallpaperIds.none, 'Solid color'),
      (green, 'Solid color'),
      (_sea.id, 'Custom'),
      ('${WallpaperIds.importedPrefix}deleted', 'Match theme'),
      ('dev.example/aurora', 'Match theme'),
    ]) {
      await pump(tester, selected: stored);
      for (final label in ['Match theme', 'Solid color', 'Custom']) {
        expect(
          tester.getSemantics(find.text(label)),
          isSemantics(
            isButton: true,
            hasSelectedState: true,
            isSelected: label == selected,
            isInMutuallyExclusiveGroup: true,
          ),
          reason: '$stored stored, $label shown',
        );
      }
    }
    final tops = {
      for (final source in sources.values) tester.getTopLeft(source).dy,
    };
    expect(tops, hasLength(1));
    semantics.dispose();
  });

  testWidgets('a source returns to what it showed last', (tester) async {
    await pump(tester, selected: green);
    await tester.tap(sources['theme']!);
    expect(sent(), WallpaperIds.theme);
    await pump(tester);
    await tester.tap(sources['color']!);
    expect(sent(), green);
    await tester.tap(sources['custom']!);
    expect(sent(), _sea.id);
  });

  testWidgets('custom lists every import and applies the pressed one', (
    tester,
  ) async {
    await pump(tester, selected: _hill.id, wallpapers: [_sea, _hill]);
    await tester.tap(tile(_sea.id));
    expect(sent(), _sea.id);
  });

  testWidgets('the palette can be used without a pointer', (tester) async {
    final semantics = tester.ensureSemantics();
    await pump(tester, selected: green);
    final hue = tester.getSemantics(find.byKey(const Key('color-picker-hue')));
    expect(hue.increasedValue, isNot(hue.value));
    tester.semantics.increase(find.semantics.byLabel(hue.label));
    final stepped = WallpaperIds.colorOf(sent());
    expect(stepped, isNot(WallpaperIds.colorOf(green)));
    await tester.pump(LicoMotion.micro);
    semantics.dispose();
  });

  testWidgets('custom opens without anything to show yet', (tester) async {
    await pump(tester, wallpapers: const []);
    expect(import, findsNothing);
    await tester.tap(sources['custom']!);
    await tester.pump();
    expect(intents.values, isEmpty);
    expect(import, findsOneWidget);
  });

  testWidgets('a plain color comes from a preset or from the palette', (
    tester,
  ) async {
    await pump(tester, selected: WallpaperIds.none);
    for (final preset in WallpaperColorPreset.values) {
      await tester.tap(tile(preset.id));
      expect(sent(), preset.id);
    }
    expect(find.byType(LicoColorPicker), findsNothing);
    await tester.tap(tile('palette'));
    await tester.pump();
    expect(find.byType(LicoColorPicker), findsOneWidget);

    await tester.enterText(find.byType(TextField), '#2f6b4f');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    expect(sent(), green);

    // A stored color no preset has opens the palette by itself.
    await pump(tester, selected: green);
    expect(find.byType(LicoColorPicker), findsOneWidget);
    await tester.pump(LicoMotion.micro);
  });

  testWidgets('dragging the palette stores the last color, not every one', (
    tester,
  ) async {
    await pump(tester, selected: green);
    final shade = find.descendant(
      of: find.byType(LicoColorPicker),
      matching: find.byType(CustomPaint),
    );
    final drag = await tester.startGesture(tester.getCenter(shade.first));
    for (var i = 0; i < 40; i++) {
      await drag.moveBy(const Offset(1, 0));
    }
    expect(intents.values, hasLength(1));
    await drag.up();
    await tester.pump(LicoMotion.micro);
    expect(intents.values, hasLength(2));
    await tester.pump(LicoMotion.micro);
    expect(intents.values, hasLength(2));
    expect(WallpaperIds.colorOf(sent()), isNotNull);
  });

  testWidgets('importing sends the file and waits for the outcome', (
    tester,
  ) async {
    await pump(tester, selected: _sea.id);
    await tester.tap(import);
    await tester.pump();
    expect((intents.values.single as ImportWallpaper).sourcePath, picked);
    expect(offered, containsAll(['png', 'heic', 'mp4', 'mov']));
    final busy = find.descendant(
      of: import,
      matching: find.byType(LicoLoadingIndicator),
    );
    expect(busy, findsOneWidget);
    await tester.tap(import);
    await tester.pump();
    expect(intents.values, hasLength(1));
    effects.emit(const WallpaperImportProgressed(42));
    await tester.pump();
    expect(find.textContaining('42%'), findsOneWidget);

    effects.emit(const WallpaperImportCompleted());
    await tester.pump();
    expect(busy, findsNothing);
  });

  testWidgets('a cancelled choice sends nothing', (tester) async {
    picked = null;
    await pump(tester, selected: _sea.id);
    await tester.tap(import);
    await tester.pump();
    expect(intents.values, isEmpty);
    expect(find.byType(LicoLoadingIndicator), findsNothing);
  });

  testWidgets('video is offered only where it plays', (tester) async {
    await pump(tester, selected: _sea.id, platform: TargetPlatform.windows);
    await tester.tap(import);
    await tester.pump();
    expect(offered, contains('png'));
    expect(offered, isNot(contains('mp4')));
    expect(find.textContaining('video'), findsNothing);
  });

  testWidgets('a failed import says why', (tester) async {
    await pump(tester);
    for (final (failure, text) in [
      (WallpaperImportFailure.tooLarge, 'Too large'),
      (WallpaperImportFailure.unsupported, 'can show'),
      (WallpaperImportFailure.unreadable, 'could not be imported'),
    ]) {
      effects.emit(WallpaperImportCompleted(failure: failure));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget, reason: failure.name);
      await tester.pump(LicoMotion.toastDwell);
      await tester.pumpAndSettle();
    }
  });

  testWidgets('removal is confirmed first', (tester) async {
    await pump(tester, selected: _sea.id);
    final remove = find.descendant(
      of: tile(_sea.id),
      matching: find.byType(IconButton),
    );
    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(intents.values, isEmpty);

    await tester.tap(remove);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('settings-wallpaper-remove-confirm')),
    );
    await tester.pumpAndSettle();
    expect((intents.values.single as RemoveWallpaper).id, _sea.id);
  });

  testWidgets(
    'the remove control shows for the pointer and for the keyboard',
    (tester) async {
      await pump(tester, selected: _hill.id, wallpapers: [_sea, _hill]);
      double shown() => tester
          .widget<AnimatedOpacity>(
            find.descendant(
              of: tile(_sea.id),
              matching: find.byType(AnimatedOpacity),
            ),
          )
          .opacity;
      expect(shown(), 0);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      await mouse.moveTo(tester.getCenter(tile(_sea.id)));
      await tester.pump();
      expect(shown(), 1);
      await mouse.moveTo(Offset.zero);
      await tester.pump();
      expect(shown(), 0);

      for (var i = 0; i < sources.length + 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      }
      await tester.pump();
      expect(shown(), 1);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('settings-wallpaper-remove-confirm')),
        findsOneWidget,
      );
    },
    variant: TargetPlatformVariant.desktop(),
  );

  testWidgets('a surface that cannot import offers no import', (tester) async {
    await pump(tester, wallpapers: const [], canImport: false);
    expect(sources['custom'], findsNothing);
    expect(sources['color'], findsOneWidget);
  });
}

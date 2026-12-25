import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/appearance/appearance_preset_config.dart';
import 'package:licoup/src/contracts/presentation/layout_profile.dart';
import 'package:licoup/src/contracts/presentation/loading_effect_preference.dart';
import 'package:licoup/src/contracts/presentation/presentation_preferences.dart';
import 'package:licoup/src/frontend/appearance/appearance_visuals.dart';
import 'package:licoup/src/frontend/appearance/loading_effect_catalog.dart';
import 'package:licoup/src/frontend/features/settings/ui/loading_effect_selector.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion/agent_waiting_indicator.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion/conversation_particle_field.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion/orb_waiting_indicator.dart';
import 'package:licoup/src/frontend/shared/messaging/conversation_motion_surface.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_effect.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_quarter_ring_spinner.dart';
import 'package:licoup/src/frontend/shared/ui/loading_effects/loading_loop.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

import 'layout/fixtures/layout_destination_presentation_fixture.dart';
import 'support/bundled_font_loader.dart';

ThemeData _theme(Brightness brightness) => buildLicoTheme(
  presetId: AppearancePresetIds.defaultSystem,
  platformBrightness: brightness,
);

Widget _app(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      debugShowCheckedModeBanner: false,
      // As the client does; an animated theme would tick on every pump here.
      themeAnimationDuration: Duration.zero,
      theme: _theme(brightness),
      home: Scaffold(body: Center(child: child)),
    );

LoadingLoopPainter _painter(WidgetTester tester) =>
    tester
            .widget<CustomPaint>(
              find.descendant(
                of: find.byType(LoadingLoop),
                matching: find.byType(CustomPaint),
              ),
            )
            .painter!
        as LoadingLoopPainter;

/// Premultiplied RGBA of one frame of [loop] at [phase].
Future<List<int>> _frame(
  LoadingLoop loop,
  double phase,
  LoadingPalette palette,
  Size size,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(4);
  loop.style
      .painter(AlwaysStoppedAnimation(phase), palette)
      .paint(canvas, size);
  final image = await recorder.endRecording().toImage(
    (size.width * 4).ceil(),
    (size.height * 4).ceil(),
  );
  final data = await image.toByteData();
  image.dispose();
  return data!.buffer.asUint8List();
}

void main() {
  group('preference', () {
    test('every compiled style is a valid theme value and stays unique', () {
      final ids = [for (final effect in builtInLoadingEffects) effect.id];
      expect(ids.toSet(), LoadingEffectIds.styles);
      expect(ids, hasLength(LoadingEffectIds.styles.length));
    });

    test('following the theme takes the style the theme names', () {
      String resolve(String id, String? theme) =>
          loadingEffectForId(id, themeEffectId: theme).id;
      expect(resolve(LoadingEffectIds.theme, 'stars'), 'stars');
      expect(resolve(LoadingEffectIds.scoop, 'stars'), 'scoop');
      expect(resolve(LoadingEffectIds.theme, null), 'pearls');
      expect(resolve(LoadingEffectIds.theme, 'dev.example/new'), 'pearls');
    });

    test('documents written before the styles existed follow the theme', () {
      final fallback = PresentationPreferences(
        layoutProfileId: LayoutProfileId.parse('dashboard'),
        appearancePresetId: AppearancePresetIds.defaultSystem,
        localePreference: 'system',
      );
      expect(fallback.loadingEffectId, LoadingEffectIds.theme);
      for (final id in ['spinner', 'dev.example/new']) {
        final stored = PresentationPreferences.fromJson({
          ...fallback.toJson(),
          'loadingEffectId': id,
        }, fallback: fallback);
        final rewritten =
            jsonDecode(jsonEncode(stored.copyWith(localePreference: 'zh')))
                as Map<String, Object?>;
        expect(rewritten['loadingEffectId'], id);
        expect(
          loadingEffectForId(stored.loadingEffectId, themeEffectId: 'stars').id,
          'stars',
        );
      }
    });

    test('each bundled theme names its own style', () {
      String? styleOf(Brightness brightness) =>
          _theme(brightness).extension<AppearanceVisuals>()!.loadingEffectId;
      expect(styleOf(Brightness.light), LoadingEffectIds.pearls);
      expect(styleOf(Brightness.dark), LoadingEffectIds.stars);
      for (final (id, asset) in [
        (AppearancePresetIds.taroWaffle, 'lico-taro-waffle'),
        (AppearancePresetIds.starlitGold, 'lico-starlit-gold'),
      ]) {
        final json =
            jsonDecode(
                  File(
                    'assets/appearance-presets/$asset.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>;
        expect(
          (json['tokens'] as Map)['loading-effect'],
          builtInAppearancePresetConfigs
              .firstWhere((preset) => preset.id == id)
              .tokens['loading-effect'],
        );
      }
    });

    test('a theme cannot name a style this build does not compile', () {
      final base = builtInAppearancePresetConfigs.firstWhere(
        (preset) => preset.id == AppearancePresetIds.starlitGold,
      );
      AppearancePresetValidationResult validate(String style) =>
          validateAppearancePresetConfig({
            'schemaVersion': 2,
            'id': 'starlit-custom',
            'label': {'en': 'Custom', 'zh-CN': '自定义'},
            'mode': 'dark',
            'tokens': {...base.tokens, 'loading-effect': style},
          });
      expect(
        validate('scoop').errors.join(),
        isNot(contains('loading-effect')),
      );
      for (final style in ['theme', 'fireworks']) {
        expect(
          validate(style).errors.join(),
          contains('tokens.loading-effect'),
        );
      }
    });
  });

  group('styles', () {
    for (final effect in builtInLoadingEffects) {
      testWidgets('${effect.id} loops without a seam at every size', (
        tester,
      ) async {
        for (final brightness in Brightness.values) {
          for (final size in const [
            Size.square(12),
            Size.square(16),
            Size.square(24),
            Size(38, 20),
          ]) {
            await tester.pumpWidget(
              _app(
                LicoLoadingEffectScope(
                  effect: effect,
                  child: size.width == size.height
                      ? LicoLoadingIndicator(size: size.width)
                      : AgentWaitingIndicator(size: size),
                ),
                brightness: brightness,
              ),
            );
            await tester.pump(const Duration(milliseconds: 90));
            expect(tester.takeException(), isNull);
            final loops = find.byType(LoadingLoop);
            if (loops.evaluate().isEmpty) continue;
            final loop = tester.widget<LoadingLoop>(loops);
            final palette = _painter(tester).palette;
            await tester.runAsync(() async {
              final first = await _frame(loop, 0, palette, size);
              final last = await _frame(loop, 1, palette, size);
              expect(first.any((byte) => byte != 0), isTrue);
              for (var i = 0; i < first.length; i++) {
                expect(last[i], closeTo(first[i], 6));
              }
            });
          }
        }
      });

      testWidgets('${effect.id} stops for every reason to stop', (
        tester,
      ) async {
        Widget page({required bool reduced, required bool ticking}) => _app(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: TickerMode(
                enabled: ticking,
                child: LicoLoadingEffectScope(
                  effect: effect,
                  child: const Column(
                    children: [LicoLoadingIndicator(), AgentWaitingIndicator()],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(page(reduced: false, ticking: true));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.binding.transientCallbackCount, effect.animated ? 2 : 0);
        for (final (reduced, ticking) in [(true, true), (false, false)]) {
          await tester.pumpWidget(page(reduced: reduced, ticking: ticking));
          await tester.pump(const Duration(milliseconds: 100));
          expect(
            tester.binding.transientCallbackCount,
            0,
            reason: 'reduced: $reduced, ticking: $ticking',
          );
          for (final loop in find.byType(LoadingLoop).evaluate()) {
            final paint = tester.widget<CustomPaint>(
              find.descendant(
                of: find.byWidget(loop.widget),
                matching: find.byType(CustomPaint),
              ),
            );
            expect(
              (paint.painter! as LoadingLoopPainter).phase.value,
              (loop.widget as LoadingLoop).style.restPhase,
            );
          }
        }
        await tester.pumpWidget(page(reduced: false, ticking: true));
        await tester.pump();
        expect(tester.binding.transientCallbackCount, effect.animated ? 2 : 0);
      });
    }

    testWidgets('an indicator on a control takes that control\'s ink', (
      tester,
    ) async {
      LoadingPalette palette() => _painter(tester).palette;
      Future<void> pump(Widget Function(Widget indicator) host) =>
          tester.pumpWidget(
            _app(
              LicoLoadingEffectScope(
                effect: loadingEffectForId(LoadingEffectIds.pearls),
                child: host(const LicoLoadingIndicator(size: 14)),
              ),
            ),
          );
      final colors = _theme(Brightness.light).extension<LicoThemeColors>()!;

      await pump((indicator) => indicator);
      expect(palette().mono, isFalse);

      await pump(
        (indicator) => FilledButton(onPressed: () {}, child: indicator),
      );
      expect(palette().mono, isTrue);
      expect(palette().tones.first, colors.textOnPrimary);

      await pump(
        (indicator) => FilledButton(onPressed: null, child: indicator),
      );
      expect(palette().mono, isTrue);

      await pump(
        (_) => LicoLoadingIndicator(size: 14, color: colors.textMuted),
      );
      expect(palette().tones.first, colors.textMuted);
    });
  });

  testWidgets('the reply bubble is drawn in the selected style', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const AgentWaitingIndicator()));
    expect(find.byType(OrbWaitingIndicator), findsOneWidget);

    for (final (id, matcher) in [
      (LoadingEffectIds.pearls, find.byType(LoadingLoop)),
      (LoadingEffectIds.orb, find.byType(OrbWaitingIndicator)),
      (LoadingEffectIds.ring, find.byType(LicoQuarterRingSpinner)),
    ]) {
      await tester.pumpWidget(
        _app(
          LicoLoadingEffectScope(
            effect: loadingEffectForId(id),
            child: const AgentWaitingIndicator(),
          ),
        ),
      );
      expect(matcher, findsOneWidget, reason: id);
    }
  });

  testWidgets(
    'default empty conversation is idle and effect switches preserve draft',
    (tester) async {
      var effect = loadingEffectForId(LoadingEffectIds.ring);
      late StateSetter change;
      final draft = TextEditingController(text: 'Synthetic draft');
      addTearDown(draft.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              change = setState;
              return LicoLoadingEffectScope(
                effect: effect,
                child: ConversationMotionScene(
                  conversationKey: 'synthetic-conversation',
                  visible: true,
                  assembled: false,
                  child: ConversationMotionContent(
                    child: Center(
                      child: Material(child: TextField(controller: draft)),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pump();
      final inputState = tester.state(find.byType(TextField));
      expect(find.byType(ConversationParticleField), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);

      change(() => effect = loadingEffectForId(LoadingEffectIds.particles));
      await tester.pump();
      await tester.pump();
      expect(find.byType(ConversationParticleField), findsOneWidget);
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      expect(tester.state(find.byType(TextField)), same(inputState));

      change(() => effect = loadingEffectForId(LoadingEffectIds.still));
      await tester.pump();
      await tester.pump();
      expect(find.byType(ConversationParticleField), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
      expect(tester.state(find.byType(TextField)), same(inputState));
      expect(draft.text, 'Synthetic draft');
    },
  );

  testWidgets(
    'loading renderer replaces live without rebuilding data content each tick',
    (tester) async {
      var effect = loadingEffectForId(LoadingEffectIds.pearls);
      var builds = 0;
      late StateSetter change;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              change = setState;
              return LicoLoadingEffectScope(
                effect: effect,
                child: Column(
                  children: [
                    Builder(
                      builder: (_) {
                        builds++;
                        return const Text('Ready data');
                      },
                    ),
                    const LicoLoadingIndicator(),
                  ],
                ),
              );
            },
          ),
        ),
      );
      final initialBuilds = builds;
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(builds, initialBuilds);
      change(
        () => effect = const LicoLoadingEffect(
          id: 'synthetic',
          englishLabel: 'Synthetic',
          chineseLabel: 'Synthetic',
          indicatorBuilder: _replacement,
          animated: false,
        ),
      );
      await tester.pump();
      expect(find.byKey(const Key('replacement')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Ready data'), findsOneWidget);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  group('picker', () {
    setUpAll(loadBundledVisualFonts);

    Widget picker({
      required String selected,
      ValueChanged<String>? onSelected,
      Brightness brightness = Brightness.light,
      double width = 680,
    }) => _app(
      SizedBox(
        width: width,
        child: FixtureLayoutPresentationScope(
          child: RepaintBoundary(
            child: ColoredBox(
              color: _theme(brightness).scaffoldBackgroundColor,
              child: LoadingEffectSelector(
                selectedId: selected,
                onSelected: onSelected ?? (_) {},
              ),
            ),
          ),
        ),
      ),
      brightness: brightness,
    );
    Finder tile(String id) => find.byKey(Key('settings-loading-effect-$id'));
    bool moving(WidgetTester tester, String id) => tester
        .widget<AgentWaitingIndicator>(
          find.descendant(
            of: tile(id),
            matching: find.byType(AgentWaitingIndicator),
          ),
        )
        .animate;

    testWidgets(
      'only the selected and the pointed-at preview move',
      (tester) async {
        await tester.pumpWidget(picker(selected: LoadingEffectIds.mochi));
        await tester.pump();
        expect(moving(tester, LoadingEffectIds.mochi), isTrue);
        expect(moving(tester, LoadingEffectIds.scoop), isFalse);
        expect(tester.binding.transientCallbackCount, 1);

        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        addTearDown(mouse.removePointer);
        await mouse.moveTo(tester.getCenter(tile(LoadingEffectIds.scoop)));
        await tester.pump();
        expect(moving(tester, LoadingEffectIds.scoop), isTrue);
        await mouse.moveTo(Offset.zero);
        await tester.pump();
        expect(moving(tester, LoadingEffectIds.scoop), isFalse);
      },
      variant: TargetPlatformVariant.desktop(),
    );

    testWidgets('a style can be chosen by pointer and by keyboard', (
      tester,
    ) async {
      final chosen = <String>[];
      await tester.pumpWidget(
        picker(selected: LoadingEffectIds.theme, onSelected: chosen.add),
      );
      await tester.tap(tile(LoadingEffectIds.waffle));
      expect(chosen, [LoadingEffectIds.waffle]);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(moving(tester, LoadingEffectIds.pearls), isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      expect(chosen.last, LoadingEffectIds.pearls);
    });

    testWidgets('exactly one tile is selected, whatever is stored', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      for (final (stored, label) in [
        (LoadingEffectIds.ribbon, 'Ribbon'),
        (LoadingEffectIds.theme, 'Match theme'),
        ('spinner', 'Match theme'),
      ]) {
        await tester.pumpWidget(picker(selected: stored));
        await tester.pump(const Duration(milliseconds: 300));
        for (final effectLabel in [
          'Match theme',
          for (final effect in builtInLoadingEffects) effect.englishLabel,
        ]) {
          expect(
            tester.getSemantics(find.text(effectLabel)),
            isSemantics(
              isButton: true,
              hasSelectedState: true,
              isSelected: effectLabel == label,
              isInMutuallyExclusiveGroup: true,
            ),
          );
        }
      }
      semantics.dispose();
    });

    testWidgets('tiles fit a phone-width column', (tester) async {
      await tester.pumpWidget(
        picker(selected: LoadingEffectIds.theme, width: 300),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getRect(tile(LoadingEffectIds.mochi)).right,
        lessThanOrEqualTo(
          tester.getRect(find.byType(LoadingEffectSelector)).right,
        ),
      );
    });

    for (final brightness in Brightness.values) {
      testWidgets('${brightness.name} picker', (tester) async {
        await tester.pumpWidget(
          TickerMode(
            enabled: false,
            child: picker(
              selected: LoadingEffectIds.theme,
              brightness: brightness,
            ),
          ),
        );
        await tester.pump();
        await expectLater(
          find.byType(LoadingEffectSelector),
          matchesGoldenFile('goldens/loading_effects_${brightness.name}.png'),
        );
      });
    }
  });
}

Widget _replacement(
  BuildContext context,
  double size,
  double stroke,
  Color? color,
) => const SizedBox(key: Key('replacement'));

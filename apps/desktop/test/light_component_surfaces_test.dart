import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/frontend/features/agents/ui/agent_usage_segmented_control.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_conversation_overlay_glass.dart';
import 'package:licoup/src/frontend/features/agents/ui/messaging/messaging_user_bubble_glass.dart';
import 'package:licoup/src/frontend/features/settings/ui/settings_control_metrics.dart';
import 'package:licoup/src/frontend/shared/ui/apple_glass.dart';
import 'package:licoup/src/frontend/shared/ui/continuous_stroke.dart';
import 'package:licoup/src/frontend/shared/ui/lico_glass.dart';
import 'package:licoup/src/frontend/shared/ui/lico_icon_button.dart';
import 'package:licoup/src/frontend/shared/ui/lico_selection_highlight.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

Widget _host(Widget child, {Brightness brightness = Brightness.light}) =>
    MaterialApp(
      theme: buildLicoTheme(
        presetId: 'default-system',
        platformBrightness: brightness,
      ),
      home: Scaffold(body: Center(child: child)),
    );

LicoThemeColors _colorsOf(WidgetTester tester) =>
    tester.element(find.byType(Scaffold)).licoColors;

void main() {
  for (final axis in LicoSelectionAxis.values) {
    testWidgets('a selected row is one flat lavender fill ($axis)', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          LicoSelectionLight(
            selected: true,
            radius: 12,
            axis: axis,
            child: const SizedBox(width: 200, height: 48),
          ),
        ),
      );
      final colors = _colorsOf(tester);
      final light = find.byType(LicoSelectionLight);
      expect(
        find.descendant(of: light, matching: find.byType(CustomPaint)),
        findsNothing,
      );
      final box = tester.widget<DecoratedBox>(
        find.descendant(of: light, matching: find.byType(DecoratedBox)),
      );
      final decoration = box.decoration as BoxDecoration;
      expect(decoration.color, colors.selectedSurface);
      expect(decoration.borderRadius, BorderRadius.circular(12));
      expect(
        LicoSelectionLight.contentInk(tester.element(light)),
        isNull,
        reason: 'the title keeps its reading ink on the light fill',
      );
    });
  }

  testWidgets('floating surfaces are opaque paper without a backdrop read', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Column(
          children: [
            for (final veil in [false, true])
              MessagingConversationOverlayGlass(
                borderRadius: BorderRadius.circular(16),
                readabilityVeil: veil,
                child: const SizedBox(width: 120, height: 40),
              ),
            const AppleGlassSurface(
              fillAlpha: 10,
              child: SizedBox(width: 120, height: 40),
            ),
          ],
        ),
      ),
    );
    final surfaces = find.byType(LicoGlass);
    expect(surfaces, findsNWidgets(3));
    for (final glass in tester.widgetList<LicoGlass>(surfaces)) {
      expect(glass.fill.a, 1.0);
    }
    // The filter stays mounted so editing state survives a chrome change; it
    // must be switched off, not merely covered.
    for (final filter in tester.widgetList<BackdropFilter>(
      find.byType(BackdropFilter),
    )) {
      expect(filter.enabled, isFalse);
    }
  });

  testWidgets('the user bubble stays flat and survives a theme switch', (
    tester,
  ) async {
    Widget bubble() => MessagingUserBubbleGlass(
      borderRadius: BorderRadius.circular(12),
      hovered: true,
      child: const Text('hello'),
    );
    ShapeDecoration decoration() =>
        tester
                .widget<AnimatedContainer>(
                  find.descendant(
                    of: find.byType(MessagingUserBubbleGlass),
                    matching: find.byType(AnimatedContainer),
                  ),
                )
                .decoration!
            as ShapeDecoration;

    await tester.pumpWidget(_host(bubble()));
    await tester.pumpAndSettle();
    final userBubble = _colorsOf(tester).userBubble;
    expect(userBubble.a, 1.0);
    expect(decoration().gradient!.colors.toSet(), {userBubble});
    expect(decoration().shadows, isNull);
    expect(
      (decoration().shape as ContinuousRoundedBorder).side.color.a,
      0,
      reason: 'the pastel fill carries the edge on its own',
    );

    for (final brightness in [Brightness.dark, Brightness.light]) {
      await tester.pumpWidget(_host(bubble(), brightness: brightness));
      await tester.pump(const Duration(milliseconds: 60));
      expect(tester.takeException(), isNull);
      await tester.pumpAndSettle();
    }
    expect(decoration().gradient!.colors.toSet(), {userBubble});
  });

  testWidgets('a disabled send stays violet and flat', (tester) async {
    Future<ShapeDecoration> pump(VoidCallback? onPressed) async {
      await tester.pumpWidget(
        _host(
          LicoIconButton(
            icon: const Icon(Icons.arrow_upward_rounded),
            tooltip: 'Send',
            tone: LicoIconButtonTone.brand,
            onPressed: onPressed,
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester
              .widget<AnimatedContainer>(
                find.descendant(
                  of: find.byType(LicoIconButton),
                  matching: find.byType(AnimatedContainer),
                ),
              )
              .decoration!
          as ShapeDecoration;
    }

    final ready = await pump(() {});
    final colors = _colorsOf(tester);
    expect(ready.color, colors.primary);
    expect(ready.shadows, anyOf(isNull, isEmpty));

    final idle = await pump(null);
    expect(idle.color, colors.primary.withValues(alpha: 0.4));
    expect(idle.shadows, anyOf(isNull, isEmpty));
    final icon = tester.widget<IconTheme>(
      find
          .ancestor(
            of: find.byIcon(Icons.arrow_upward_rounded),
            matching: find.byType(IconTheme),
          )
          .first,
    );
    expect(icon.data.color, colors.textOnPrimary);
  });

  testWidgets('secondary settings actions share the control height', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => FilledButton(
            style: settingsSecondaryActionStyle(context),
            onPressed: () {},
            child: const Text('Export'),
          ),
        ),
      ),
    );
    final colors = _colorsOf(tester);
    final surface = find.descendant(
      of: find.byType(FilledButton),
      matching: find.byType(Material),
    );
    final material = tester.widget<Material>(surface);
    expect(material.color, colors.surface);
    expect(material.textStyle!.color, colors.textSecondary);
    expect(tester.getSize(surface).height, settingsControlHeight);
  });

  testWidgets('segments select with the lavender fill', (tester) async {
    await tester.pumpWidget(
      _host(
        AgentUsageSegmentedTrack(
          children: [
            AgentUsageSegment(label: '7d', selected: true, onTap: () {}),
            AgentUsageSegment(label: '30d', selected: false, onTap: () {}),
          ],
        ),
      ),
    );
    final colors = _colorsOf(tester);
    BoxDecoration segment(String label) =>
        tester
                .widget<AnimatedContainer>(
                  find.ancestor(
                    of: find.text(label),
                    matching: find.byType(AnimatedContainer),
                  ),
                )
                .decoration!
            as BoxDecoration;
    expect(segment('7d').color, colors.selectedSurface);
    expect((segment('7d').border! as Border).top.color, colors.brandBorder);
    expect(segment('30d').color, Colors.transparent);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:licoup/src/contracts/presentation/loading_effect_preference.dart';
import 'package:licoup/src/frontend/appearance/loading_effect_catalog.dart';
import 'package:licoup/src/frontend/features/agents/ui/conversation/canonical_group_conversation_pane/strategy.dart';
import 'package:licoup/src/frontend/shared/ui/lico_activity_animations.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_effect.dart';
import 'package:licoup/src/frontend/shared/ui/lico_loading_indicator.dart';
import 'package:licoup/src/frontend/shared/ui/lico_skeleton.dart';
import 'package:licoup/src/frontend/shared/ui/lico_status_dot.dart';
import 'package:licoup/src/frontend/shared/ui/theme.dart';

/// Counts how often its own layer is painted.
final class _PaintCounter extends CustomPainter {
  _PaintCounter(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_PaintCounter oldDelegate) => false;
}

void main() {
  final loops = <String, Widget>{
    'status dot': const LicoStatusDot(color: Colors.purple, pulsing: true),
    'assistant capsule': AssistantToggleButton(
      active: true,
      configured: true,
      label: 'Assistant',
      status: GroupAssistantStatusLight.ready,
      onTap: () {},
      onEdit: () {},
    ),
    'shimmer': const LicoShimmerMask(enabled: true, child: Text('Working')),
    'refresh': const LicoSpinningRefreshIcon(),
    'skeleton': const LicoSkeleton(width: 80, height: 12),
    'loading': LicoLoadingEffectScope(
      effect: loadingEffectForId(LoadingEffectIds.pearls),
      child: const LicoLoadingIndicator(),
    ),
  };

  for (final MapEntry(key: name, value: loop) in loops.entries) {
    testWidgets('$name moves without touching the page around it', (
      tester,
    ) async {
      var layouts = 0;
      var paints = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: buildLicoTheme(),
          themeAnimationDuration: Duration.zero,
          home: Scaffold(
            body: LayoutBuilder(
              builder: (context, constraints) {
                layouts++;
                return CustomPaint(
                  painter: _PaintCounter(() => paints++),
                  child: Center(child: SizedBox(width: 200, child: loop)),
                );
              },
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.transientCallbackCount, greaterThan(0));
      final (layoutsBefore, paintsBefore) = (layouts, paints);
      for (var frame = 0; frame < 10; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(layouts, layoutsBefore);
      expect(paints, paintsBefore);
    });
  }

  testWidgets('a status dot holds still when settled or under reduced motion', (
    tester,
  ) async {
    for (final (pulsing, reduced) in [(false, false), (true, true)]) {
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: LicoStatusDot(color: Colors.purple, pulsing: pulsing),
        ),
      );
      await tester.pump();
      expect(tester.binding.transientCallbackCount, 0);
      expect(find.byType(FadeTransition), findsNothing);
    }
  });
}

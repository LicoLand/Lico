import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:licoup/src/frontend/shared/mascot/mascot_expression_motion.dart';

Widget _app(Widget child, {bool reduced = false}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: Center(child: child),
  ),
);

const _figure = Key('figure');

void main() {
  // Regression: translateByDouble's fourth argument is the homogeneous w
  // component. Passing 0 zeroed matrix entry m[15], projecting every point of
  // the subtree to infinity so the painted content rasterized as fully
  // transparent — sticker messages and the whole picker grid went blank.
  for (final (id, kind) in [
    ('happy', MascotExpressionMotionKind.bounce),
    ('wink', MascotExpressionMotionKind.sway),
    ('neutral', MascotExpressionMotionKind.breathe),
  ]) {
    testWidgets('$kind transform keeps a unit homogeneous component', (
      tester,
    ) async {
      await tester.pumpWidget(
        _app(
          MascotExpressionMotion(
            expressionId: id,
            size: 96,
            child: const SizedBox(key: _figure, width: 96, height: 96),
          ),
        ),
      );
      // Let the entrance finish and sample several idle-loop phases.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 400));
        final figure = tester.renderObject(find.byKey(_figure));
        final painted = figure.getTransformTo(
          tester.renderObject(find.byType(MascotExpressionMotion)),
        );
        expect(painted.storage[15], closeTo(1.0, 1e-9));
        expect(painted.determinant(), isNonZero);
        expect(painted.storage.every((v) => v.isFinite), isTrue);
      }
    });
  }

  testWidgets('the entrance grows the figure to its full size', (tester) async {
    await tester.pumpWidget(
      _app(
        const MascotExpressionMotion(
          expressionId: 'neutral',
          size: 96,
          child: SizedBox(key: _figure, width: 96, height: 96),
        ),
      ),
    );
    double width() => tester.getRect(find.byKey(_figure)).width;
    await tester.pump();
    expect(width(), lessThan(70));
    await tester.pump(const Duration(seconds: 1));
    expect(width(), closeTo(96, 4));
  });

  testWidgets('an idling figure repaints without rebuilding or laying out', (
    tester,
  ) async {
    var layouts = 0;
    await tester.pumpWidget(
      _app(
        LayoutBuilder(
          builder: (context, constraints) {
            layouts++;
            return const MascotExpressionMotion(
              expressionId: 'wink',
              size: 96,
              child: SizedBox(key: _figure, width: 96, height: 96),
            );
          },
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    final settled = layouts;
    final before = tester.getRect(find.byKey(_figure));
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.getRect(find.byKey(_figure)), isNot(before));
    expect(layouts, settled);
  });

  testWidgets('reduced motion returns the child unwrapped', (tester) async {
    await tester.pumpWidget(
      _app(
        const MascotExpressionMotion(
          expressionId: 'wink',
          size: 96,
          child: SizedBox(width: 96, height: 96),
        ),
        reduced: true,
      ),
    );
    await tester.pump();
    expect(
      find.descendant(
        of: find.byType(MascotExpressionMotion),
        matching: find.byType(Flow),
      ),
      findsNothing,
    );
    expect(find.byType(SizedBox), findsOneWidget);
  });
}

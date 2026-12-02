import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/ui/core/christmas_snow.dart';

void main() {
  for (final (start, startsSnowing) in [
    (DateTime(2026, 11, 30, 23, 59, 59), true),
    (DateTime(2027, 1, 6, 23, 59, 59), false),
  ]) {
    testWidgets('snow changes at the midnight following $start', (
      tester,
    ) async {
      var now = start;
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: ChristmasSnow(
            now: () => now,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
            ),
          ),
        ),
      );
      final flakes = find.descendant(
        of: find.byType(ChristmasSnow),
        matching: find.byType(CustomPaint),
      );
      expect(flakes, startsSnowing ? findsNothing : findsOneWidget);
      await tester.tapAt(const Offset(100, 100));
      now = now.add(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(flakes, startsSnowing ? findsOneWidget : findsNothing);
      await tester.tapAt(const Offset(100, 100));
      expect(taps, 2);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('rechecks on resume and respects reduced motion', (tester) async {
    var now = DateTime(2027);
    Widget app(bool reduceMotion) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: ChristmasSnow(now: () => now, child: const SizedBox()),
      ),
    );
    await tester.pumpWidget(app(true));
    expect(find.byType(CustomPaint), findsNothing);
    await tester.pumpWidget(app(false));
    expect(find.byType(CustomPaint), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    now = DateTime(2027, 1, 8);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.byType(CustomPaint), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}

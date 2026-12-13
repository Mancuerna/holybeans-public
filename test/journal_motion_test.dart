import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/ui/core/favorite_icon.dart';
import 'package:holybeans/ui/shell/journal_navigation_bar.dart';

import 'helpers/ui_test_support.dart';

void main() {
  Future<void> show(WidgetTester tester, {bool reduced = false}) async {
    var selected = 1;
    var favorite = true;
    await tester.pumpWidget(
      localizedApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: StatefulBuilder(
            builder: (context, update) => Scaffold(
              body: Center(
                child: IconButton(
                  isSelected: favorite,
                  icon: FavoriteIcon(selected: favorite),
                  onPressed: () => update(() => favorite = !favorite),
                ),
              ),
              bottomNavigationBar: JournalNavigationBar(
                selected: selected,
                onSelected: (index) => update(() => selected = index),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double heartScale(WidgetTester tester) => tester
      .widget<Transform>(
        find
            .descendant(
              of: find.byType(FavoriteIcon),
              matching: find.byType(Transform),
            )
            .first,
      )
      .transform
      .getMaxScaleOnAxis();

  int steamLines(WidgetTester tester) {
    final steam = find.byKey(const ValueKey('beans-steam'));
    final canvas = _SteamCanvas();
    tester
        .widget<CustomPaint>(steam)
        .painter!
        .paint(canvas, tester.getSize(steam));
    return canvas.lines;
  }

  for (final reduced in [false, true]) {
    testWidgets('steam only follows a tap on Beans, reduced=$reduced', (
      tester,
    ) async {
      await show(tester, reduced: reduced);
      expect(steamLines(tester), 0);
      await tapBottomDestination(tester, 0);
      await tester.tap(find.byIcon(Icons.coffee_outlined));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(steamLines(tester), reduced ? 0 : 2);
      await tester.pump(const Duration(milliseconds: 600));
      expect(steamLines(tester), 0);
    });

    testWidgets('the heart beats once on adding a favorite, reduced=$reduced', (
      tester,
    ) async {
      await show(tester, reduced: reduced);
      expect(heartScale(tester), 1);
      await tester.tap(find.byIcon(Icons.favorite_rounded));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.favorite_border_rounded), findsOneWidget);
      await tester.tap(find.byIcon(Icons.favorite_border_rounded));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 110));
      expect(
        heartScale(tester),
        reduced ? equals(1) : inInclusiveRange(1.1, 1.15),
      );
      await tester.pump(const Duration(milliseconds: 250));
      expect(heartScale(tester), 1);
    });
  }
}

class _SteamCanvas extends Fake implements Canvas {
  int lines = 0;

  @override
  void drawPath(Path path, Paint paint) {
    if (paint.color.a > 0 && !path.getBounds().isEmpty) lines++;
  }
}

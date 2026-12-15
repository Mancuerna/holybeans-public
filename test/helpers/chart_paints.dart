import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Count real paint calls in a two-layer chart, including inherited repaints.
Future<({int background, int live})> countChartPaints(
  WidgetTester tester,
  Finder chart,
  Future<void> Function() action,
) async {
  final paints = find.descendant(of: chart, matching: find.byType(CustomPaint));
  expect(paints, findsNWidgets(2));
  final background = tester.renderObject<RenderCustomPaint>(paints.first);
  final live = tester.renderObject<RenderCustomPaint>(paints.last);
  final previous = debugOnProfilePaint;
  var backgrounds = 0;
  var updates = 0;
  debugOnProfilePaint = (object) {
    previous?.call(object);
    if (identical(object, background)) backgrounds++;
    if (identical(object, live)) updates++;
  };
  try {
    await action();
    return (background: backgrounds, live: updates);
  } finally {
    debugOnProfilePaint = previous;
  }
}

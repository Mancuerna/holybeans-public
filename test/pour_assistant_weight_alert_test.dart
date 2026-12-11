import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/device_feedback.dart';
import 'package:holybeans/domain/pour_plan.dart';
import 'package:holybeans/ui/brews/brew_scale_session.dart';
import 'package:holybeans/ui/brews/pour_assistant/pour_assistant_page.dart';

import 'helpers/fake_scale.dart';
import 'helpers/manual_stopwatch.dart';
import 'helpers/ui_test_support.dart';

class _Feedback extends DeviceFeedback {
  int weightCues = 0;

  @override
  Future<void> pourTarget() async => weightCues++;
}

void main() {
  testWidgets('weight cues follow the ratio edited in the assistant', (
    tester,
  ) async {
    final scale = FakeScale(name: 'Test scale', connected: true);
    final feedback = _Feedback();
    final formClock = ManualStopwatch();
    final assistantClock = ManualStopwatch();
    final session = BrewScaleSession(
      scale,
      feedback: feedback,
      stopwatch: formClock,
    );
    final plan = PourPlan(
      doseGrams: 10,
      ratio: 14,
      pours: 2,
      pourIntervalSeconds: 12,
    );
    session.pourAlert.configure([
      for (final step in plan.steps) step.targetGrams,
    ]);
    session.setPourAlert(true);
    addTearDown(() {
      session.dispose();
      scale.dispose();
    });
    await tester.pumpWidget(
      localizedApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showPourAssistant(
              context,
              plan: plan,
              session: session,
              feedback: feedback,
              stopwatch: () => assistantClock,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('pour-ratio')), '18');
    await tester.pump();
    expect(find.text('Total water: 180 g'), findsOneWidget);
    final start = find.byKey(const ValueKey('pour-start'));
    await tester.scrollUntilVisible(
      start,
      200,
      scrollable: verticalScrollable(find.byType(PourAssistantPage)),
    );
    await tester.tap(start);
    await tester.pump();
    expect(find.text('Pour up to 90 g'), findsOneWidget);

    // Both screens receive the same readings when the form follows the scale
    // timer. At 8 g/s the cue leads each target by 10 g.
    session.timerStarted(0);
    for (var grams = 0; grams <= 180; grams += 2) {
      assistantClock.elapsed = Duration(milliseconds: grams * 125);
      formClock.elapsed = assistantClock.elapsed;
      scale.emit(grams.toDouble());
      if (grams == 96) {
        await tester.pump(const Duration(milliseconds: 250));
        expect(find.text('Pour up to 180 g'), findsOneWidget);
      }
      expect(
        feedback.weightCues,
        [80, 170].where((cue) => grams >= cue).length,
        reason: 'weight on scale: $grams g',
      );
    }

    await tester.tap(find.byKey(const ValueKey('pour-finish')));
    await tester.pumpAndSettle();
    // Back in the form, a fresh run uses its original 70 g first target.
    session.timerReset();
    session.timerStarted(0);
    for (var grams = 0; grams <= 60; grams += 2) {
      formClock.elapsed = Duration(milliseconds: grams * 125);
      scale.emit(grams.toDouble());
      expect(feedback.weightCues, grams < 60 ? 2 : 3);
    }
  });
}

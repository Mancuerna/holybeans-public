import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/device_feedback.dart';
import 'package:holybeans/ui/brews/brew_pours_draft.dart';
import 'package:holybeans/ui/brews/brew_scale_session.dart';
import 'package:holybeans/ui/brews/brew_timer.dart';
import 'package:holybeans/ui/brews/brew_water_plan.dart';

import 'fake_scale.dart';
import 'manual_stopwatch.dart';
import 'ui_test_support.dart';

class _Feedback extends DeviceFeedback {
  int cues = 0;
  @override
  Future<void> pourTarget() {
    cues++;
    return super.pourTarget();
  }
}

Future<void> exercisePourAlerts(WidgetTester tester) async {
  final feedback = _Feedback();
  final watch = ManualStopwatch();
  final scale = FakeScale(name: 'Test scale', connected: true);
  final session = BrewScaleSession(scale, stopwatch: watch, feedback: feedback);
  final draft = BrewPoursDraft()
    ..bloomCount = 0
    ..pourCount = 2
    ..expandWaterPlan(true);
  final dose = TextEditingController(text: '10');
  final water = TextEditingController(text: '40');
  final minutes = TextEditingController();
  final seconds = TextEditingController();
  final timer = BrewTimer(minutes: minutes, seconds: seconds);
  try {
    await tester.pumpWidget(
      localizedApp(
        home: Scaffold(
          body: ListView(
            children: [
              BrewWaterPlan(
                draft: draft,
                dose: dose,
                water: water,
                timer: timer,
                scale: session,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('pour-weight-alert'));
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('40 g').first);
    await tester.pumpAndSettle();
    session.timerStarted(0);
    for (var grams = 0; grams <= 40; grams++) {
      watch.elapsed += const Duration(milliseconds: 250);
      scale.emit(grams.toDouble());
      expect(
        feedback.cues,
        grams < 15
            ? 0
            : grams < 35
            ? 1
            : 2,
      );
    }
    session.timerStopped();
  } finally {
    await tester.pumpWidget(const SizedBox.shrink());
    session.dispose();
    scale.dispose();
    timer.dispose();
    draft.dispose();
    for (final c in [dose, water, minutes, seconds]) {
      c.dispose();
    }
  }
}

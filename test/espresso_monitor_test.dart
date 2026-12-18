import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/scale_recording.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_form_sections.dart';
import 'package:holybeans/ui/brews/espresso_monitor.dart';
import 'package:holybeans/ui/brews/extraction_chart.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/app_theme.dart';

import 'helpers/fake_pressure_sensor.dart';
import 'helpers/fake_scale.dart';
import 'helpers/manual_stopwatch.dart';
import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

Finder _key(String key) => find.byKey(ValueKey(key));

Future<void> _tap(WidgetTester tester, String key) async {
  final button = _key(key);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<(BrewFormModel, FakeScale, ManualStopwatch)> _mount(
  WidgetTester tester, {
  Size size = const Size(780, 360),
  bool espresso = true,
  FakePressureSensor? sensor,
  double textScale = 1,
  String language = 'en',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final db = memoryDatabase();
  final repository = JournalRepository(db);
  final coffee = await repository.createCoffee(name: 'Test', roaster: 'R');
  final method = await repository.createMethod(
    name: espresso ? 'Espresso' : 'V60',
    category: espresso ? 'espresso' : 'pourover',
  );
  final scale = FakeScale(name: 'Test scale', connected: true)..emit(0);
  final clock = ManualStopwatch();
  final model = BrewFormModel(
    services: AppServices.forJournal(
      repository,
      parameterSettings: BrewParameterSettings(db),
      scale: scale,
      pressureSensor: sensor,
    ),
    initialCoffeeId: coffee,
    initialMethodId: method,
    initialDoseGrams: 18,
    coffees: await repository.allCoffees(),
    scaleStopwatch: clock,
  );
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox.shrink());
    model.dispose();
    scale.dispose();
    sensor?.dispose();
    await db.close();
  });
  await tester.pumpWidget(
    localizedApp(
      locale: Locale(language),
      theme: AppTheme.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ListenableBuilder(
            listenable: model,
            builder: (_, _) => BrewTimingSection(model: model),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  scale.commands.clear();
  return (model, scale, clock);
}

void main() {
  testWidgets('filter keeps its existing chart controls', (tester) async {
    await _mount(tester, espresso: false);
    expect(_key('chart-timer-toggle'), findsOneWidget);
    expect(_key('expand-extraction'), findsNothing);
  });

  testWidgets(
    'wait, first drop, changing views, automatic stop and saved samples share one session',
    (tester) async {
      final (model, scale, clock) = await _mount(
        tester,
        size: const Size(360, 780),
      );
      await _tap(tester, 'expand-extraction');
      expect(
        tester.getSize(_key('monitor-chart')).width,
        closeTo(780 * .54, 1),
      );
      expect(scale.commands, isEmpty);
      await _tap(tester, 'scale-wait-drip');
      expect(scale.commands, [ScaleCommand.tare]);
      await _tap(tester, 'minimize-extraction');
      expect(model.scaleSession!.waitingForDrip, isTrue);
      await _tap(tester, 'expand-extraction');
      for (final grams in [0.0, 0.1, 1.1, 1.5]) {
        scale.emit(grams);
      }
      await tester.pump();
      expect(model.timer.running, isTrue);
      expect(scale.commands, [ScaleCommand.tare, ScaleCommand.startTimer]);
      void sample(int ms, double grams) {
        clock.elapsed = Duration(milliseconds: ms);
        scale.emit(grams, timerRunning: true, timerMs: ms, flow: 2);
      }

      sample(0, 2);
      sample(1000, 4);
      await tester.pump(const Duration(seconds: 1));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(EspressoMonitor), findsNothing);
      expect(model.timer.running, isTrue);
      sample(2000, 6);
      await _tap(tester, 'expand-extraction');
      expect(scale.commands, [ScaleCommand.tare, ScaleCommand.startTimer]);
      for (var ms = 3000; ms <= 17000; ms += 1000) {
        sample(ms, 2 + ms / 500);
      }
      await tester.pump(const Duration(seconds: 17));
      expect(
        model.timer.running,
        isTrue,
        reason: 'Target alone does not stop the shot',
      );
      expect(
        tester
            .widget<LinearProgressIndicator>(
              find.byType(LinearProgressIndicator),
            )
            .value,
        1,
      );
      for (var ms = 17100; ms <= 18300; ms += 100) {
        sample(ms, 36);
      }
      await tester.pump();
      expect(model.timer.running, isFalse);
      expect(model.timer.elapsedSeconds, 17);
      expect(model.draft.firstDrip.text, isEmpty);
      expect(model.draft.beverage.text, '36');
      expect(scale.commands.last, ScaleCommand.stopTimer);
      expect(find.text('00:17'), findsOneWidget);
      expect(find.byType(EspressoMonitor), findsOneWidget);
      await _tap(tester, 'monitor-timer');
      expect(find.byType(EspressoMonitor), findsNothing);
      final saved = await model.save();
      final result = await model.repository.brewCurve(saved!.id);
      expect(result!.curve.weight.take(4), [2, 4, 6, 8]);
      expect(result.curve.weight.last, 36);
      expect(result.curve.timesMs, model.devices.curve!.timesMs);
    },
  );

  testWidgets(
    'manual stop fills the same pressure, first drop and weight fields',
    (tester) async {
      final sensor = FakePressureSensor(name: 'Pressure', connected: true);
      final (model, scale, clock) = await _mount(tester, sensor: sensor);
      await _tap(tester, 'chart-timer-toggle');
      scale.emit(0);
      await _tap(tester, 'expand-extraction');
      await tester.pump(const Duration(seconds: 3));
      await _tap(tester, 'monitor-first-drip');
      final drip = model.draft.firstDrip.text;
      expect(drip, isNotEmpty);
      sensor.emit(9.2);
      for (var i = 1; i < 6; i++) {
        clock.elapsed = Duration(seconds: i);
        scale.emit(i * 5, timerRunning: true);
      }
      sensor.emit(7);
      await tester.pump();
      expect(_key('curve-series-pressure'), findsOneWidget);
      await _tap(tester, 'curve-series-flow');
      await _tap(tester, 'monitor-timer');
      expect(model.draft.pressure.text, '9.2');
      expect(model.draft.firstDrip.text, drip);
      expect(model.draft.beverage.text, '25');
      expect(model.devices.curve!.pressure, contains(9.2));
      final gesture = await tester.startGesture(
        tester.getCenter(_key('monitor-chart')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(_key('monitor-sample'), findsOneWidget);
      expect(
        tester.widget<Text>(_key('monitor-sample')).data,
        isNot(contains('g/s')),
      );
      await gesture.up();
      await tester.pump();
      expect(_key('monitor-sample'), findsNothing);
      await _tap(tester, 'scale-reset');
      expect(model.devices.curve, isNull);
      expect(model.timer.elapsedSeconds, 0);
      expect(scale.commands.last, ScaleCommand.tare);
    },
  );

  testWidgets(
    'small landscape, large Spanish text, cancel, start and disconnect',
    (tester) async {
      final (model, scale, _) = await _mount(
        tester,
        size: const Size(568, 280),
        textScale: 2,
        language: 'es',
      );
      await _tap(tester, 'expand-extraction');
      await _tap(tester, 'monitor-tare');
      await _tap(tester, 'scale-wait-drip');
      await _tap(tester, 'scale-wait-drip-cancel');
      expect(scale.commands, [ScaleCommand.tare, ScaleCommand.tare]);
      await _tap(tester, 'monitor-timer');
      expect(model.timer.running, isTrue);
      expect(scale.commands.last, ScaleCommand.tareAndStartTimer);
      scale.lose();
      await tester.pump();
      expect(model.timer.running, isFalse);
      expect(find.text('Báscula desconectada'), findsOneWidget);
      await _tap(tester, 'minimize-extraction');
      expect(find.byType(ExtractionChart), findsNothing);
    },
  );
}

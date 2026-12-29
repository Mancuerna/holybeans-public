import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/brew_monitor_settings.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/domain/scale_recording.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_form_sections.dart';
import 'package:holybeans/ui/brews/brew_monitor.dart';
import 'package:holybeans/ui/brews/extraction_chart.dart';
import 'package:holybeans/ui/brews/water_target_visibility.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/app_theme.dart';

import 'helpers/fake_pressure_sensor.dart';
import 'helpers/fake_scale.dart';
import 'helpers/fake_water_target_settings.dart';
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
    waterTargets: WaterTargetVisibility(
      openSettings: () async => FakeWaterTargetSettings(),
    ),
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
  const portrait = Size(360, 780);
  const landscape = Size(780, 360);
  Future<void> rotate(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    await tester.pumpAndSettle();
  }

  testWidgets('manual is the default even when the screen rotates', (
    tester,
  ) async {
    final (model, _, _) = await _mount(tester, size: portrait);
    await _tap(tester, 'chart-timer-toggle');
    await rotate(tester, landscape);
    expect(find.byType(BrewMonitor), findsNothing);
    model.timer.stop();
  });

  testWidgets('start opens once, respects minimize and keeps the result', (
    tester,
  ) async {
    final (model, scale, clock) = await _mount(tester, size: portrait);
    await model.services.brewMonitor.save(BrewMonitorMode.onStart);
    await _tap(tester, 'chart-timer-toggle');
    expect(find.byType(BrewMonitor), findsOneWidget);
    final commands = [...scale.commands];
    scale.emit(0);
    await rotate(tester, landscape);
    await rotate(tester, portrait);
    expect(find.byType(BrewMonitor), findsOneWidget);
    await _tap(tester, 'minimize-extraction');
    clock.elapsed = const Duration(seconds: 2);
    scale.emit(5, timerRunning: true);
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(BrewMonitor), findsNothing);
    expect(model.timer.running, isTrue);
    expect(scale.commands, commands);
    await _tap(tester, 'expand-extraction');
    await _tap(tester, 'monitor-timer');
    expect(model.timer.running, isFalse);
    expect(find.byType(BrewMonitor), findsOneWidget);
  });

  testWidgets('starting inside the monitor never stacks another monitor', (
    tester,
  ) async {
    final (model, _, _) = await _mount(tester);
    await model.services.brewMonitor.save(BrewMonitorMode.onStart);
    await _tap(tester, 'expand-extraction');
    await _tap(tester, 'monitor-timer');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(BrewMonitor), findsNothing);
    expect(model.timer.running, isTrue);
    model.timer.stop();
  });

  testWidgets('rotation mode starts in landscape and honors manual minimize', (
    tester,
  ) async {
    final (model, _, _) = await _mount(tester, size: portrait);
    await model.services.brewMonitor.save(BrewMonitorMode.rotate);
    await rotate(tester, landscape);
    expect(find.byType(BrewMonitor), findsNothing);
    await _tap(tester, 'chart-timer-toggle');
    expect(find.byType(BrewMonitor), findsOneWidget);
    await _tap(tester, 'minimize-extraction');
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(BrewMonitor), findsNothing);
    await rotate(tester, portrait);
    await rotate(tester, landscape);
    expect(find.byType(BrewMonitor), findsOneWidget);
    model.timer.stop();
  });

  for (final espresso in [false, true]) {
    testWidgets(
      'repeated rotations preserve the recording (espresso=$espresso)',
      (tester) async {
        final (model, scale, clock) = await _mount(
          tester,
          espresso: espresso,
          size: portrait,
        );
        await model.services.brewMonitor.save(BrewMonitorMode.rotate);
        await _tap(tester, 'chart-timer-toggle');
        expect(find.byType(BrewMonitor), findsNothing);
        final commands = [...scale.commands];
        scale.emit(0);
        for (var i = 1; i <= 5; i++) {
          clock.elapsed = Duration(seconds: i);
          scale.emit(i * 3, timerRunning: true, timerMs: i * 1000);
          await tester.pump(const Duration(seconds: 1));
          await rotate(tester, i.isOdd ? landscape : portrait);
          expect(
            find.byType(BrewMonitor),
            i.isOdd ? findsOneWidget : findsNothing,
          );
          expect(model.timer.running, isTrue);
          expect(scale.commands, commands);
        }
        await _tap(tester, 'monitor-timer');
        expect(model.timer.running, isFalse);
        expect(find.byType(BrewMonitor), findsOneWidget);
        await rotate(tester, portrait);
        expect(find.byType(BrewMonitor), findsNothing);
        expect(
          model.devices.curve!.weight,
          containsAllInOrder([3, 6, 9, 12, 15]),
        );
        expect(scale.commands, [...commands, ScaleCommand.stopTimer]);
      },
    );
  }

  for (final espresso in [false, true]) {
    testWidgets(
      '${espresso ? "espresso" : "filter"} uses the full height between the header and footer',
      (tester) async {
        final (model, scale, clock) = await _mount(
          tester,
          espresso: espresso,
          language: 'es',
          size: const Size(775, 375),
          textScale: 1.15,
        );
        await _tap(tester, 'expand-extraction');
        await _tap(tester, 'monitor-timer');
        scale.emit(0);
        clock.elapsed = const Duration(seconds: 1);
        scale.emit(2, flow: 2, timerRunning: true);
        await tester.pump(const Duration(seconds: 1));
        final header = tester.getRect(_key('minimize-extraction'));
        final chart = tester.getRect(_key('extraction-chart'));
        final timer = tester.getRect(_key('monitor-timer'));
        final legend = _key('curve-series-flow');
        expect(tester.getCenter(legend).dy, header.center.dy);
        expect(tester.getRect(legend).bottom, lessThanOrEqualTo(chart.top));
        final canvas = find.descendant(
          of: _key('extraction-chart'),
          matching: find.byType(CustomPaint),
        );
        expect(tester.getRect(canvas), chart);
        expect(chart.height, closeTo(269, 1));
        expect(timer.height, greaterThanOrEqualTo(50));
        expect(timer.top, greaterThan(chart.bottom));
        await _tap(tester, 'curve-series-flow');
        expect(model.timer.running, isTrue);
        expect(tester.getRect(canvas), chart);
        await _tap(tester, 'monitor-timer');
      },
    );
  }

  testWidgets(
    'free filter preserves timing, water, ratio and excess on return',
    (tester) async {
      final (model, scale, clock) = await _mount(tester, espresso: false);
      model.draft.water.text = '270';
      await tester.pump();
      expect(_key('chart-timer-toggle'), findsOneWidget);
      await _tap(tester, 'expand-extraction');
      expect(_key('scale-wait-drip'), findsNothing);
      expect(_key('monitor-water-targets'), findsNothing);
      expect(_key('monitor-first-drip'), findsNothing);
      expect(find.text('Free pour'), findsOneWidget);
      expect(
        tester.widget<ExtractionChart>(_key('monitor-chart')).targetWeightGrams,
        270,
      );
      await _tap(tester, 'monitor-timer');
      scale.emit(0);
      clock.elapsed = const Duration(seconds: 10);
      scale.emit(180, flow: 4, timerRunning: true);
      await tester.pump(const Duration(seconds: 10));
      expect(find.text('1:10'), findsOneWidget);
      expect(find.textContaining('90 g'), findsOneWidget);
      clock.elapsed = const Duration(seconds: 20);
      scale.emit(275, timerRunning: true);
      await tester.pump(const Duration(seconds: 10));
      expect(find.textContaining('Over target'), findsOneWidget);
      await _tap(tester, 'monitor-timer');
      expect(model.draft.water.text, '275');
      expect(model.devices.filterWaterTarget, 270);
      await _tap(tester, 'monitor-timer');
      expect(find.byType(BrewMonitor), findsNothing);
      expect(find.textContaining('Over target'), findsOneWidget);
    },
  );

  testWidgets(
    'plan labels and visibility follow the same scale session in both views',
    (tester) async {
      final (model, scale, clock) = await _mount(
        tester,
        espresso: false,
        language: 'es',
        size: const Size(320, 680),
        textScale: 2,
      );
      model.draft.water.text = '300';
      model.draft.pours
        ..setCount(BrewPourKind.bloom, 2)
        ..setCount(BrewPourKind.pour, 3)
        ..setWaterPlanBloomRatio(2)
        ..expandWaterPlan(true);
      await tester.pumpAndSettle();
      ExtractionChart chart(String key) =>
          tester.widget<ExtractionChart>(_key(key));
      final labels = chart('scale-live-chart').weightTargets
          .map((t) => t.label)
          .toList();
      expect(labels, [
        'Bloom 1 · 1:2 · 36 g',
        'Bloom 2 · 1:2 · 72 g',
        'Vertido 1 · 148 g',
        'Vertido 2 · 224 g',
        'Vertido 3 · 300 g',
      ]);
      await _tap(tester, 'water-targets-toggle');
      await _tap(tester, 'expand-extraction');
      expect(chart('monitor-chart').weightTargets, isEmpty);
      await _tap(tester, 'monitor-water-targets');
      expect(chart('monitor-chart').weightTargets.map((t) => t.label), labels);
      expect(chart('monitor-chart').weightTargets.first.active, isTrue);
      expect(chart('monitor-chart').monitorWindow, MonitorWindow.filter);
      await _tap(tester, 'monitor-timer');
      final commands = [...scale.commands];
      void emit(int seconds, double grams) {
        clock.elapsed = Duration(seconds: seconds);
        scale.emit(grams, timerRunning: true, timerMs: seconds * 1000);
      }

      emit(0, 0);
      emit(5, 36);
      await tester.pump(const Duration(seconds: 5));
      expect(find.text('Bloom 2'), findsOneWidget);
      for (var t = 6; t <= 9; t++) {
        emit(t, 36);
      }
      await tester.pump(const Duration(seconds: 4));
      expect(find.text('Pausa'), findsOneWidget);
      expect(find.text('Siguiente'), findsOneWidget);
      expect(find.text('Bloom 2'), findsOneWidget);
      expect(find.text('72 g'), findsOneWidget);
      expect(model.timer.running, isTrue);
      emit(15, 72);
      emit(28, 148);
      emit(36, 180);
      await tester.pump(const Duration(seconds: 27));
      expect(
        chart('monitor-chart').weightTargets.singleWhere((t) => t.active).grams,
        224,
      );
      expect(find.text('Vertido 2 de 3'), findsOneWidget);
      expect(find.text('Faltan'), findsOneWidget);
      await _tap(tester, 'minimize-extraction');
      expect(tester.widget<Switch>(_key('water-targets-toggle')).value, isTrue);
      expect(
        chart('scale-live-chart').weightTargets
            .singleWhere((t) => t.active)
            .grams,
        224,
      );
      emit(43, 224);
      for (var t = 60; t <= 66; t++) {
        emit(t, 300);
      }
      await tester.pump(const Duration(seconds: 30));
      await _tap(tester, 'expand-extraction');
      expect(find.text('00:06'), findsOneWidget);
      expect(find.text('Drenaje'), findsWidgets);
      expect(model.timer.running, isTrue);
      expect(scale.commands, commands);
      emit(67, 302);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Drenaje'), findsNothing);
      await _tap(tester, 'monitor-timer');
      expect(model.draft.water.text, '302');
      expect(chart('monitor-chart').weightTargets.map((t) => t.label), labels);
      await _tap(tester, 'minimize-extraction');
      expect(model.timer.running, isFalse);
      expect(scale.commands.last, ScaleCommand.stopTimer);
      final saved = await model.save();
      final result = await model.repository.brewCurve(saved!.id);
      expect(result!.curve.weight.last, 302);
      expect(
        result.curve.weight,
        containsAllInOrder([36, 72, 148, 180, 224, 300]),
      );
    },
  );

  test('live windows grow in whole blocks for each method', () {
    expect(MonitorWindow.filter.spanMs(1000), 180000);
    expect(MonitorWindow.filter.spanMs(180001), 240000);
    expect(MonitorWindow.espresso.spanMs(1000), 30000);
    expect(MonitorWindow.espresso.spanMs(30001), 45000);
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
        tester.getSize(_key('extraction-chart')).width,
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
      expect(find.byType(BrewMonitor), findsNothing);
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
      expect(find.byType(BrewMonitor), findsOneWidget);
      await _tap(tester, 'monitor-timer');
      expect(find.byType(BrewMonitor), findsNothing);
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
        tester.getCenter(_key('extraction-chart')),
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

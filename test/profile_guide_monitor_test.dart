import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/base_extraction_profiles.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_timer.dart';
import 'package:holybeans/ui/brews/pressure_assistant/pressure_reference_page.dart';
import 'package:holybeans/ui/brews/pressure_assistant/shot_guide_chart.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/profiles/profile_guide_chart.dart';
import 'package:holybeans/ui/profiles/profile_guide_monitor.dart';
import 'package:holybeans/ui/profiles/profile_guide_page.dart';
import 'package:holybeans/ui/profiles/profile_guide_summary.dart';
import 'package:holybeans/ui/profiles/profile_library_page.dart';

import 'helpers/fake_pressure_sensor.dart';
import 'helpers/fake_scale.dart';
import 'helpers/manual_stopwatch.dart';
import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await BaseExtractionProfiles.catalog;
  });

  void phone(WidgetTester tester) {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  final toggle = find.byKey(const ValueKey('profile-guide-toggle'));
  for (final systemBack in [false, true]) {
    testWidgets(
      'a base profile returns to the same shot in one step (system back: $systemBack)',
      (tester) async {
        phone(tester);
        final db = memoryDatabase();
        addTearDown(db.close);
        final sensor = FakePressureSensor(name: 'Sensor', connected: true);
        addTearDown(sensor.dispose);
        final scale = FakeScale(name: 'Scale', connected: true);
        addTearDown(scale.dispose);
        final clock = ManualStopwatch();
        final repo = JournalRepository(db);
        final coffee = await repo.createCoffee(
          name: 'Coffee',
          roaster: 'R',
          initialGrams: 250,
        );
        final method = await repo.createMethod(
          name: 'Lever',
          category: 'espresso',
        );
        final model = BrewFormModel(
          services: AppServices.forJournal(
            repo,
            parameterSettings: BrewParameterSettings(db),
            pressureSensor: sensor,
            scale: scale,
          ),
          scaleStopwatch: clock,
          coffees: await repo.allCoffees(),
          initialCoffeeId: coffee,
          initialMethodId: method,
        );
        addTearDown(model.dispose);
        await tester.pumpWidget(
          localizedApp(
            locale: const Locale('es'),
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          Scaffold(body: PressureAssistantButton(model: model)),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await settleWithWorkers(tester);
        final assistant = find.byType(PressureAssistantButton);
        await tester.tap(assistant);
        await settleWithWorkers(tester);
        await tester.tap(find.text('Perfiles de extracción'));
        await settleWithWorkers(tester);
        await tester.enterText(find.byType(TextField), 'Modern 6 Bar');
        await tester.pumpAndSettle();
        Future<void> useProfile() async {
          final use = find.text('Usar en esta extracción');
          await tester.ensureVisible(use);
          await tester.tap(use);
          await settleWithWorkers(tester);
          expect(find.byType(ProfileGuidePage), findsOneWidget);
        }

        await useProfile();
        await tester.tap(find.byType(BackButton));
        await settleWithWorkers(tester);
        expect(find.byType(ProfileLibraryPage), findsOneWidget);
        await useProfile();
        await tester.tap(toggle);
        scale.emit(0);
        for (final grams in [12.0, 30.0, 45.0, 53.2]) {
          clock.elapsed += const Duration(seconds: 6);
          await tester.pump(const Duration(seconds: 6));
          scale.emit(grams);
        }
        sensor.emit(6.3);
        await tester.pump();
        tester.view.physicalSize = const Size(740, 360);
        await tester.pumpAndSettle();
        expect(find.byType(ProfileGuideMonitor), findsOneWidget);
        final chart = find.byType(ProfileGuideChart);
        expect(
          tester.widget<ProfileGuideChart>(chart).pressureTrace.last.value,
          6.3,
        );
        expect(
          tester
              .widget<ProfileGuideSummary>(find.byType(ProfileGuideSummary))
              .pressureActual,
          6.3,
        );
        expect(
          tester.getRect(chart).right,
          lessThan(tester.getRect(find.byType(ProfileGuideSummary)).left),
        );
        await tester.tap(find.text('Separadas'));
        await tester.pumpAndSettle();
        expect(find.byType(ShotGuideChart), findsNWidgets(2));
        expect(model.timer.running, isTrue);
        if (systemBack) {
          tester.view.physicalSize = const Size(360, 740);
          await tester.pumpAndSettle();
          expect(find.byType(ProfileGuideMonitor), findsNothing);
          expect(find.byType(ShotGuideChart), findsNWidgets(2));
        }
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        final elapsed = model.timer.elapsedSeconds;
        expect(elapsed, greaterThanOrEqualTo(2));
        expect(find.text('Volver al tiro').hitTestable(), findsOneWidget);
        if (systemBack) {
          await tester.binding.handlePopRoute();
        } else {
          await tester.tap(find.text('Volver al tiro'));
        }
        await settleWithWorkers(tester);
        expect(assistant, findsOneWidget);
        expect(model.timer.running, isFalse);
        expect(model.draft.timeSeconds, elapsed);
        expect(model.draft.profile.text, 'Modern 6 Bar');
        expect(model.pressureSession!.peakBar, 6.3);
        expect(await db.select(db.brews).get(), isEmpty);
        expect(await model.save(), isNotNull);
        final shot = await db.select(db.brews).getSingle();
        expect(shot.pressureBar, 6.3);
        expect(shot.doseGrams, 18);
        expect((await repo.brewCurve(shot.id))!.curve.weight.last, 53.2);
        expect(shot.beverageGrams, 53.2);
        expect(shot.extractionProfileJson, model.draft.extractionProfileJson);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'portrait lock supports a single pressure curve, reset and minimize',
    (tester) async {
      phone(tester);
      final timer = BrewTimer(
        minutes: TextEditingController(),
        seconds: TextEditingController(),
      );
      addTearDown(() {
        timer.dispose();
        timer.minutes.dispose();
        timer.seconds.dispose();
      });
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('en'),
          home: ProfileGuidePage(
            timer: timer,
            profile: ExtractionProfile.example(
              'p',
              'Lever',
            ).copyWith(flow: [], primary: 'pressure', targetGrams: 36),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Expand extraction chart'));
      await tester.pumpAndSettle();
      expect(find.byType(ProfileGuideMonitor), findsOneWidget);
      expect(find.text('— / 36.0 g'), findsOneWidget);
      expect(find.textContaining('g/s'), findsNothing);
      expect(
        tester.widget<ShotGuideChart>(find.byType(ShotGuideChart)).unit,
        'bar',
      );
      await tester.tap(toggle);
      await tester.pump(const Duration(seconds: 2));
      await tester.tap(find.byTooltip('Minimize extraction chart'));
      await tester.pumpAndSettle();
      expect(timer.running, isTrue);
      expect(timer.elapsedSeconds, greaterThanOrEqualTo(2));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Back to shot'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.restart_alt));
      await tester.pumpAndSettle();
      expect(find.text('Back to shot'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'short landscape windows keep both plots and controls usable with large text',
    (tester) async {
      phone(tester);
      tester.view.physicalSize = const Size(568, 320);
      final timer = BrewTimer(
        minutes: TextEditingController(),
        seconds: TextEditingController(),
      );
      addTearDown(() {
        timer.dispose();
        timer.minutes.dispose();
        timer.seconds.dispose();
      });
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: ProfileGuidePage(
            timer: timer,
            profile: ExtractionProfile.example('p', 'Lever'),
          ),
        ),
      );
      await tester.tap(toggle);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('Separadas'));
      await tester.pumpAndSettle();
      final charts = find.byType(ShotGuideChart);
      expect(charts, findsNWidgets(2));
      expect(tester.getRect(charts.last).bottom, lessThanOrEqualTo(320));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Volver al tiro').hitTestable(), findsOneWidget);
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.tap(find.byTooltip('Minimizar gráfica de extracción'));
      await tester.pumpAndSettle();
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
}

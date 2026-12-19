import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/brews/brew_details_sheet.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

Finder _detail(String label) => find.descendant(
  of: find.byType(BrewDetailsSheet),
  matching: find.text(label),
);

/// Labels of the detail tiles, in reading order.
List<String> tileLabels(WidgetTester tester, List<String> labels) {
  final found = [
    for (final label in labels)
      if (_detail(label).evaluate().isNotEmpty) label,
  ];
  Offset at(String label) => tester.getTopLeft(_detail(label).first);
  return found..sort((a, b) {
    final dy = at(a).dy.compareTo(at(b).dy);
    return dy != 0 ? dy : at(a).dx.compareTo(at(b).dx);
  });
}

void main() {
  const labels = [
    'Dose',
    'Grind setting',
    'Water',
    'Beverage weight',
    'Ratio',
    'Temperature',
    'Time',
    'Pre-infusion',
    'First drip',
    'Peak pressure',
    'Blooms',
    'Bloom time',
    'Pours',
    'TDS',
    'EY',
    'Rating',
  ];

  Future<void> openBrew(WidgetTester tester, AppDatabase database) async {
    await tester.pumpWidget(
      HolyBeansApp(
        services: AppServices(database: database),
        initialLocale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
    await tapBottomDestination(tester, 2);
    await tester.tap(find.text('Ordered coffee').first);
    await tester.pumpAndSettle();
  }

  testWidgets('history shows the grams from each portion and unfrozen coffee', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final coffee = await repo.createCoffee(
      name: 'Ordered coffee',
      roaster: 'R',
      initialGrams: 20,
    );
    final lot = (await repo.coffeeLots(coffee)).single.id;
    await repo.freezeCoffeePortions(
      lotId: lot,
      amounts: [10, 5],
      frozenDate: '2026-10-19',
    );
    final portions = await repo.frozenPortionsForLot(lot);
    await repo.createBrew(
      coffeeId: coffee,
      lotId: lot,
      methodName: 'V60',
      doseGrams: 16,
      frozenSource: FrozenBrewSource(
        portionId: portions.first.id,
        lotId: lot,
        grams: 10,
        additional: {portions.last.id: 4},
      ),
    );
    await openBrew(tester, db);
    expect(_detail('${portions.first.label} · 10 g'), findsOneWidget);
    expect(_detail('${portions.last.label} · 4 g'), findsOneWidget);
    expect(_detail('Unfrozen coffee · 2 g'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  for (final category in ['filter', 'espresso']) {
    testWidgets(
      '$category saved curve chooses statistics by method, not pressure',
      (tester) async {
        final database = memoryDatabase();
        addTearDown(database.close);
        final repository = JournalRepository(database);
        final coffee = await repository.createCoffee(
          name: 'Ordered coffee',
          roaster: 'R',
        );
        final method = await repository.createMethod(
          name: 'Custom method',
          category: category,
        );
        final water = await repository.createWaterProfile(name: 'Detail water');
        final brew = await repository.createBrew(
          coffeeId: coffee,
          methodId: method,
          methodName: 'Custom method',
          doseGrams: 18,
          grinderName: 'Detail grinder',
          waterProfileId: water,
          notes: 'Detail notes',
        );
        await repository.saveScaleCurve(
          brew,
          ShotCurve(
            timesMs: const [0, 1000, 2000, 3000],
            flow: const [0, 2, 1, 0],
            weight: const [0, 1, 2, 3],
          ),
        );
        await openBrew(tester, database);
        final curveHeading = find.text('Extraction curve');
        for (final value in [
          'Detail grinder',
          'Detail water',
          'Detail notes',
        ]) {
          expect(
            tester
                .getBottomLeft(
                  find.descendant(
                    of: find.byType(BrewDetailsSheet),
                    matching: find.text(value),
                  ),
                )
                .dy,
            lessThan(tester.getTopLeft(curveHeading).dy),
          );
        }
        await tester.ensureVisible(find.byKey(const ValueKey('curve-readout')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('curve-flow-value')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('curve-flow-mean')),
          category == 'espresso' ? findsOneWidget : findsNothing,
        );
        expect(
          find.byKey(const ValueKey('curve-flow-median')),
          category == 'espresso' ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  }

  testWidgets('filter details read recipe, timing, pours, then results', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final database = memoryDatabase();
    addTearDown(database.close);
    final repository = JournalRepository(database);
    final coffee = await repository.createCoffee(
      name: 'Ordered coffee',
      roaster: 'R',
    );
    final method = await repository.createMethod(
      name: 'V60',
      category: 'filter',
    );
    final brewId = await repository.createBrew(
      coffeeId: coffee,
      methodName: 'V60',
      methodId: method,
      doseGrams: 15,
      grindSetting: '22',
      grinderName: 'Visible grinder',
      waterGrams: 250,
      beverageGrams: 210,
      timeSeconds: 180,
      temperatureC: 93,
      bloomSeconds: 30,
      pours: BrewPours(bloomCount: 2, pourCount: 3),
      tdsPercent: 1.35,
      rating: 8,
    );
    await repository.rateBrew(
      brewId,
      rating: 8,
      notes: null,
      tasting: const BrewTasting(balance: 0, strength: 0),
    );
    await openBrew(tester, database);
    final grinder = find.descendant(
      of: find.byType(BrewDetailsSheet),
      matching: find.text('Visible grinder'),
    );
    for (final label in ['Grind setting', 'Blooms', 'Pours', 'Rating']) {
      expect(
        tester.getTopLeft(grinder).dy,
        greaterThan(tester.getBottomLeft(find.text(label).first).dy),
      );
    }
    expect(
      tester.getBottomLeft(grinder).dy,
      lessThan(tester.getTopLeft(find.text('Tasting')).dy),
    );
    expect(tileLabels(tester, labels), [
      'Dose',
      'Grind setting',
      'Water',
      'Beverage weight',
      'Ratio',
      'Temperature',
      'Time',
      'Blooms',
      'Bloom time',
      'Pours',
      'TDS',
      'EY',
      'Rating',
    ]);
    expect(
      tester.getTopLeft(find.text('Beverage weight')).dy,
      greaterThan(tester.getBottomLeft(find.text('Grind setting').first).dy),
    );
    // The old ambiguous "Bloom" label is gone from the tiles.
    expect(find.text('Bloom'), findsNothing);
    // The grind setting is a figure, not repeated beside the grinder.
    await tester.drag(_detail('Ratio'), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Grind setting', skipOffstage: false), findsOneWidget);
    expect(
      find.byKey(const ValueKey('open-sensory-map-button')),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('espresso details keep the three shot times together', (
    tester,
  ) async {
    final database = memoryDatabase();
    addTearDown(database.close);
    final repository = JournalRepository(database);
    final coffee = await repository.createCoffee(
      name: 'Ordered coffee',
      roaster: 'R',
    );
    final method = await repository.createMethod(
      name: 'Linea',
      category: 'espresso',
    );
    await repository.createBrew(
      coffeeId: coffee,
      methodName: 'Linea',
      methodId: method,
      doseGrams: 17,
      beverageGrams: 42,
      timeSeconds: 34,
      preinfusionSeconds: 8,
      firstDripSeconds: 4,
      temperatureC: 90,
      pressureBar: 7.1,
      tdsPercent: 8.66,
    );
    await openBrew(tester, database);
    // The sensory map is for filter coffee only.
    expect(find.byKey(const ValueKey('open-sensory-map-button')), findsNothing);
    expect(
      find.byKey(const ValueKey('open-espresso-map-button')),
      findsOneWidget,
    );
    expect(tileLabels(tester, labels), [
      'Dose',
      'Beverage weight',
      'Ratio',
      'Time',
      'Pre-infusion',
      'First drip',
      'Temperature',
      'Peak pressure',
      'TDS',
      'EY',
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}

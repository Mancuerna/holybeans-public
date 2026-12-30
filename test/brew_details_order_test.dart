import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/brews/brew_details_sheet.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

Finder _detail(String label) => find.descendant(
  of: find.byType(BrewDetailsSheet),
  matching: find.text(label),
);

/// Sheet labels in reading order.
List<String> detailLabels(WidgetTester tester, List<String> labels) {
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
  final curve = ShotCurve(
    timesMs: const [0, 1000, 2000, 3000],
    flow: const [0, 2, 1, 0],
    weight: const [0, 1, 2, 3],
  );
  const labels = [
    'Dose',
    'Equipment',
    'Grinder',
    'Grind setting',
    'Accessories',
    'Blooms and pours',
    'Result',
    'Tasting',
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
          beverageGrams: 40,
          tdsPercent: 9,
          grinderName: 'Detail grinder',
          waterProfileId: water,
          notes: 'Detail notes',
        );
        await repository.saveScaleCurve(brew, curve);
        await openBrew(tester, database);
        final map = find.byKey(
          ValueKey(
            category == 'espresso'
                ? 'open-espresso-map-button'
                : 'open-sensory-map-button',
          ),
        );
        const order = [
          'EY',
          'Equipment',
          'Detail grinder',
          'Detail water',
          'Extraction curve',
          'Detail notes',
        ];
        expect(detailLabels(tester, order), order);
        expect(
          tester.getBottomLeft(_detail('EY')).dy,
          lessThan(tester.getTopLeft(map).dy),
        );
        expect(
          tester.getBottomLeft(map).dy,
          lessThan(tester.getTopLeft(_detail('Equipment')).dy),
        );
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

  testWidgets(
    'filter keeps one grid above collapsible equipment, curve, pours and tasting',
    (tester) async {
      tester.view.physicalSize = const Size(375, 834);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final database = memoryDatabase();
      addTearDown(database.close);
      final repository = JournalRepository(database);
      final coffee = await repository.createCoffee(
        name: 'Ordered coffee',
        roaster: 'R',
        initialGrams: 250,
        paidPriceCents: 1500,
      );
      final method = await repository.createMethod(
        name: 'V60',
        category: 'filter',
      );
      Future<String> tool(String name) =>
          repository.createTool(name: name, methodIds: [method]);
      final old = await tool('Old filter');
      final paper = await tool('Paper filter');
      final dripper = await tool('Drip Assist');
      await tool('Unused tool');
      final brewId = await repository.createBrew(
        methodToolIds: [old, paper, dripper],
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
        pours: BrewPours(
          bloomCount: 2,
          pourCount: 3,
          phases: const [
            BrewPourPhase(kind: BrewPourKind.pour, number: 1, waterGrams: 70),
          ],
        ),
        tdsPercent: 1.35,
        rating: 8,
      );
      await repository.saveScaleCurve(brewId, curve);
      await repository.mergeTools(sourceId: old, targetId: paper);
      await repository.setMethodToolArchived(paper, archived: true);
      await repository.rateBrew(
        brewId,
        rating: 8,
        notes: null,
        tasting: const BrewTasting(balance: 0, strength: 0),
      );
      await openBrew(tester, database);
      final badge = find.descendant(
        of: find.descendant(
          of: find.byType(BrewDetailsSheet),
          matching: find.byType(DetailHeader),
        ),
        matching: find.byType(RatingBadge),
      );
      expect(tester.widget<RatingBadge>(badge).rating, 8);
      expect(_detail('Visible grinder'), findsOneWidget);
      expect(_detail('22'), findsOneWidget);
      expect(_detail('Drip Assist, Paper filter'), findsOneWidget);
      expect(_detail('30 s'), findsOneWidget);
      final grid = find.descendant(
        of: find.byType(BrewDetailsSheet),
        matching: find.byType(StatGrid),
      );
      expect(grid, findsOneWidget);
      expect(detailLabels(tester, labels), [
        'Dose',
        'Grind setting',
        'Water',
        'Beverage weight',
        'Ratio',
        'Time',
        'Temperature',
        'Bloom time',
        'Blooms',
        'Pours',
        'TDS',
        'EY',
        'Equipment',
        'Grinder',
        'Accessories',
        'Tasting',
      ]);
      final details = find.byKey(const ValueKey('brew-recorded-pour-details'));
      final map = find.byKey(const ValueKey('open-sensory-map-button'));
      final equipment = _detail('Equipment');
      expect(
        tester.getBottomLeft(grid).dy,
        lessThan(tester.getTopLeft(map).dy),
      );
      expect(
        tester.getBottomLeft(map).dy,
        lessThan(tester.getTopLeft(equipment).dy),
      );
      expect(
        find.descendant(of: grid, matching: find.text('Cost')),
        findsOneWidget,
      );
      await tester.ensureVisible(equipment);
      await tester.pumpAndSettle();
      await tester.tap(equipment);
      await tester.pumpAndSettle();
      expect(_detail('Visible grinder'), findsNothing);
      expect(_detail('Drip Assist, Paper filter'), findsNothing);
      expect(_detail('22'), findsOneWidget);
      expect(_detail('Extraction curve'), findsOneWidget);
      await tester.tap(equipment);
      await tester.pumpAndSettle();
      expect(_detail('Visible grinder'), findsOneWidget);
      expect(_detail('Drip Assist, Paper filter'), findsOneWidget);
      expect(
        tester.getBottomLeft(_detail('Accessories')).dy,
        lessThan(tester.getTopLeft(_detail('Extraction curve')).dy),
      );
      expect(
        tester.getBottomLeft(_detail('Extraction curve')).dy,
        lessThan(tester.getTopLeft(details).dy),
      );
      await tester.ensureVisible(details);
      await tester.pumpAndSettle();
      final collapsed = tester.getSize(details).height;
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(tester.getSize(details).height, greaterThan(collapsed));
      expect(
        tester.getBottomLeft(details).dy,
        lessThan(tester.getTopLeft(_detail('Tasting')).dy),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets('espresso shows cost next to a zero share without a map', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 834);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final coffee = await repo.createCoffee(
      name: 'Ordered coffee',
      roaster: 'R',
      initialGrams: 250,
      paidPriceCents: 1500,
    );
    await repo.saveBrewWithOutcome(
      BrewInput(
        coffeeId: coffee,
        methodName: 'Espresso',
        doseGrams: 18,
        grindSetting: '9.3',
        beverageGrams: 45.1,
        timeSeconds: 22,
        temperatureC: 92,
        pressureBar: 7.6,
        firstDripSeconds: 6,
        consumedPercent: 0,
      ),
    );
    await openBrew(tester, db);
    expect(_detail('0%'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('open-espresso-map-button')),
      findsNothing,
    );
    final grid = tester.widget<StatGrid>(
      find.descendant(
        of: find.byType(BrewDetailsSheet),
        matching: find.byType(StatGrid),
      ),
    );
    expect(grid.grouped, isTrue);
    expect(grid.items.last.label, 'Cost');
    final share = tester.getTopLeft(_detail('My share'));
    final cost = tester.getTopLeft(_detail('Cost'));
    expect(cost.dy, share.dy);
    expect(cost.dx, greaterThan(share.dx));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('revealing hidden values restores the grid, gear and map', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final coffee = await repo.createCoffee(
      name: 'Ordered coffee',
      roaster: 'R',
    );
    final method = await repo.createMethod(name: 'V60');
    final paper = await repo.createMethodTool(methodId: method, name: 'Paper');
    await repo.createBrew(
      coffeeId: coffee,
      methodId: method,
      methodName: 'V60',
      methodToolIds: [paper],
      doseGrams: 15,
      beverageGrams: 210,
      tdsPercent: 1.35,
      rating: 9,
      bloomSeconds: 30,
      pours: BrewPours(bloomCount: 1),
    );
    await BrewParameterSettings(db).saveHidden({
      BrewParameter.tools,
      BrewParameter.bloomCount,
      BrewParameter.rating,
      BrewParameter.tds,
      BrewParameter.ey,
    });
    await openBrew(tester, db);
    final map = find.byKey(const ValueKey('open-sensory-map-button'));
    final badge = find.descendant(
      of: find.byType(BrewDetailsSheet),
      matching: find.byType(RatingBadge),
    );
    expect(_detail('5 hidden values, Show'), findsOneWidget);
    expect(_detail('Equipment'), findsNothing);
    expect(_detail('Paper'), findsNothing);
    expect(_detail('TDS'), findsNothing);
    expect(_detail('Blooms'), findsNothing);
    expect(_detail('Bloom time'), findsOneWidget);
    expect(map, findsNothing);
    expect(badge, findsNothing);
    await tester.tap(find.byKey(const ValueKey('brew-detail-hidden')));
    await tester.pumpAndSettle();
    expect(_detail('Equipment'), findsOneWidget);
    expect(_detail('Paper'), findsOneWidget);
    expect(_detail('TDS'), findsOneWidget);
    expect(_detail('Blooms'), findsOneWidget);
    expect(_detail('30 s'), findsOneWidget);
    expect(map, findsOneWidget);
    expect(badge, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets(
    'espresso pairs temperature with pressure and groups shot timings',
    (tester) async {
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
      expect(
        find.byKey(const ValueKey('open-sensory-map-button')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('open-espresso-map-button')),
        findsOneWidget,
      );
      expect(detailLabels(tester, labels), [
        'Dose',
        'Beverage weight',
        'Ratio',
        'Time',
        'Temperature',
        'Peak pressure',
        'Pre-infusion',
        'First drip',
        'TDS',
        'EY',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
}

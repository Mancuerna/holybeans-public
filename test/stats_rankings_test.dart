import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/stats_insights.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/stats/stats_page.dart';
import 'package:holybeans/ui/stats/stats_view_model.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

final _now = DateTime(2024, 2, 29);

Brew _brew(
  String id,
  String coffee,
  String? bag, {
  DateTime? date,
  double? rating,
}) => Brew(
  id: id,
  coffeeId: coffee,
  lotId: bag,
  recipientIsPortafilter: false,
  methodName: 'V60',
  isFavorite: false,
  isPreGround: false,
  brewedAtMs: (date ?? _now).millisecondsSinceEpoch,
  createdAtMs: 0,
  updatedAtMs: 0,
  rating: rating,
);

Coffee _coffee(String id) => Coffee(
  id: id,
  name: id,
  roaster: 'North',
  isFavorite: false,
  isDecaf: false,
  createdAtMs: 0,
  updatedAtMs: 0,
);

CoffeeComponent _component(String id, String variety, {int position = 0}) =>
    CoffeeComponent(
      id: '$id-$position',
      coffeeId: id,
      position: position,
      variety: variety,
      country: position == 0 ? 'Kenia' : 'Kenya',
      process: 'Washed',
    );

void main() {
  test('the four rankings count unique bags and coffees within the period', () {
    final data = prepareStats((
      brews: [
        _brew('1', 'A', 'a', date: DateTime(2024), rating: 8),
        _brew('2', 'A', 'a', rating: 10),
        _brew('3', 'A', 'b'),
        _brew('4', 'B', 'c'),
        _brew('5', 'A', null, rating: 6),
        _brew('6', 'C', 'd', date: DateTime(2023, 12, 31, 23, 59)),
        _brew('7', 'C', 'e', date: DateTime(2024, 3)),
        _brew('8', 'C', 'f', date: DateTime(2023, 2, 28, 23, 59)),
        _brew('9', 'C', 'g', date: DateTime(2023, 3)),
      ],
      coffees: [
        for (final id in ['A', 'B', 'C', 'Unused']) _coffee(id),
      ],
      components: [
        for (final id in ['A', 'B', 'C', 'Unused']) _component(id, 'SL9'),
        _component('A', ' sl9 ', position: 1),
      ],
      methods: const [],
      lots: [
        for (final (id, date) in [
          ('a', '2023-12-31'),
          ('b', '2024-01-01'),
          ('later', '2024-03-01'),
        ])
          CoffeeLot(
            id: id,
            coffeeId: 'A',
            initialGrams: 250,
            purchaseDate: date,
            createdAtMs: 0,
            updatedAtMs: 0,
          ),
      ],
      prices: const {'A': 40},
      range: StatsRange.thisYear,
      now: _now,
      language: 'es',
      remaining: 0,
      frozen: 0,
    ));
    // Bag a is counted in the rankings even though it was bought last year.
    expect(data.spent, 10);
    expect(data.roasterPrices.single.bags, 1);
    expect(data.stats.count, 5);
    expect(data.stats.days, 60);
    expect(data.previous!.brews.single.id, '8');
    expect(data.period, StatsPeriod.month);
    expect(data.perPeriod.map((p) => p.value), [1, 4]);
    for (final (mode, count, rating) in [
      (StatsCount.brews, 5, 8),
      (StatsCount.bags, 3, 9),
      (StatsCount.coffees, 2, 8),
    ]) {
      final ranks = data.stats.rankings[mode]!;
      for (final items in [
        ranks.varieties,
        ranks.processes,
        ranks.origins,
        ranks.roasters,
      ]) {
        expect(items.single.count, count);
        expect(items.single.averageRating, rating);
      }
    }
  });

  testWidgets('Este año and Ver todos preserve the selected count and order', (
    tester,
  ) async {
    final coffees = [for (var i = 0; i < 7; i++) _coffee('$i')];
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('es'),
        home: StatsPage(
          coffees: coffees,
          components: [
            for (var i = 0; i < 7; i++) _component('$i', i < 2 ? 'SL9' : 'V$i'),
          ],
          brews: [
            for (var i = 0; i < 7; i++) _brew('b$i', '$i', 'bag$i'),
            _brew('extra', '0', 'second'),
            _brew('repeat', '0', 'second'),
            for (var i = 0; i < 5; i++) _brew('v$i', '6', 'bag6'),
            _brew('old', '0', 'old', date: DateTime(2023, 12, 31)),
          ],
          methods: const [],
          remainingGrams: 0,
          frozenGrams: 0,
          now: _now,
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Finder key(String value) => find.byKey(ValueKey('stats-$value'));
    await tap(key('range-year'));
    expect(
      find.descendant(of: key('overview'), matching: find.text('15')),
      findsOne,
    );
    await tap(find.text('Este año'));
    expect(
      find.descendant(of: key('overview'), matching: find.text('14')),
      findsOne,
    );
    await tap(find.descendant(of: key('tabs'), matching: find.text('Cafés')));
    Future<void> checkFirst(String name, String count) async {
      final first = key('varieties-0');
      await tester.scrollUntilVisible(
        first,
        150,
        scrollable: verticalScrollable(key('list-beans')),
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: first, matching: find.text(name)), findsOne);
      expect(find.descendant(of: first, matching: find.text(count)), findsOne);
    }

    Future<void> selectMode(String mode) async {
      final chip = key('count-$mode');
      await tester.scrollUntilVisible(
        chip,
        -150,
        scrollable: verticalScrollable(key('list-beans')),
      );
      await tap(chip);
    }

    await checkFirst('V6', '6 preparaciones');
    await selectMode('bags');
    await checkFirst('SL9', '3 bolsas');
    await selectMode('coffees');
    await checkFirst('SL9', '2 cafés');
    expect(key('varieties-5'), findsNothing);
    await tap(key('varieties-all'));
    expect(
      find.descendant(of: key('varieties-5'), matching: find.text('V6')),
      findsOne,
    );
    expect(find.text('1 café'), findsNWidgets(5));
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(key('varieties-5'), findsNothing);
    expect(key('varieties-all'), findsOne);
  });

  testWidgets('the journal restores the count mode after restarting', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final coffee = await repo.createCoffee(
      name: 'A',
      roaster: 'North',
      initialGrams: 250,
    );
    final lot = (await repo.coffeeLots(coffee)).single.id;
    for (var i = 0; i < 2; i++) {
      await repo.createBrew(coffeeId: coffee, lotId: lot, methodName: 'V60');
    }
    Future<void> open() async {
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Stats'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TabBar),
          matching: find.text('Coffees'),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.text('2 brews'), findsOne);
    final bags = find.byKey(const ValueKey('stats-count-bags'));
    await tester.tap(bags);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await open();
    expect(tester.widget<ChoiceChip>(bags).selected, isTrue);
    expect(find.text('1 bag'), findsOne);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

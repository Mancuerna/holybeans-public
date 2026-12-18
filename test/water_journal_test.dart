import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/equipment_overview.dart';
import 'package:holybeans/data/repositories/history_pages.dart';
import 'package:holybeans/data/repositories/history_query.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/repositories/water_results.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/stats/stats_page.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late String alpha;
  late String beta;
  late String a;
  late String b;
  late String unused;
  final today = DateTime(2026, 12, 18, 11);
  setUp(() {
    db = memoryDatabase();
    repo = JournalRepository(db);
  });
  tearDown(() => db.close());
  Future<void> seed() async {
    alpha = await repo.createCoffee(name: 'Alpha', roaster: 'North');
    beta = await repo.createCoffee(name: 'Beta', roaster: 'South');
    a = await repo.createWaterProfile(
      name: 'Daily',
      ghPpmAsCaCO3: 80,
      khPpmAsCaCO3: 40,
    );
    b = await repo.createWaterProfile(
      name: 'Light',
      ghPpmAsCaCO3: 30,
      khPpmAsCaCO3: 10,
    );
    unused = await repo.createWaterProfile(name: 'No brews');
    for (final (bean, water, method, rating, days)
        in <(String, String?, String, double?, int)>[
          (alpha, a, 'V60', 8, 0),
          (alpha, a, 'V60', null, 1),
          (alpha, a, 'V60', 9, 2),
          (alpha, b, 'V60', 7, 14),
          (beta, b, 'V60', 10, 15),
          (alpha, b, 'Espresso', 9, 14),
          (beta, null, 'V60', 5, 0),
        ]) {
      final id = await repo.createBrew(
        coffeeId: bean,
        waterProfileId: water,
        methodName: method,
        rating: rating,
        brewedAt: today.subtract(Duration(days: days)),
      );
      if (days == 2) await repo.setBrewArchived(id, archived: true);
    }
  }

  test('equipment counts match both history engines after a rename, including archived and unrated brews', () async {
    await seed();
    await repo.equipment.updateWaterProfile(id: a, name: 'Light');
    final use = await repo.reads.watchWaterUses().first;
    expect(use.keys, unorderedEquals([a, b]));
    expect(use.containsKey(unused), isFalse);
    expect(use[a], (
      count: 3,
      rated: 2,
      rating: 8.5,
      lastMs: today.millisecondsSinceEpoch,
    ));
    final pages = HistoryPages(repo.reads);
    expect(await pages.waters(), {a: 'Light', b: 'Light'});
    final HistoryQuery query = (
      text: 'alpha',
      archived: true,
      ascending: false,
      coffeeId: alpha,
      waterProfileId: a,
      methodId: null,
      methodName: 'V60',
      grinderName: null,
      toolIds: const [],
      startMs: null,
      endMs: null,
      minimumRating: null,
    );
    final rows = await repo.reads.analytics();
    final coffees = await db.select(db.coffees).get();
    final page = await pages.page(query, coffees);
    final indices = selectHistory((
      brews: rows,
      coffees: coffees,
      query: query,
      toolMatches: null,
    ));
    expect(page.rows.map((r) => r.id), indices.map((i) => rows[i].id));
    expect(page.rows, hasLength(3));
    expect(page.rows.every((row) => row.waterProfileId == a), isTrue);
    final comparison = WaterResults.fromBrews(rows);
    expect(comparison.overall.scores.map((s) => s.id), unorderedEquals([a, b]));
  });

  test('same coffee and method comparisons exclude unlinked brews and unrelated cups', () async {
    await seed();
    final data = WaterResults.fromBrews(await repo.reads.analytics());
    expect(data.count, 6);
    final pair = data.matched.single;
    expect(pair.coffeeId, alpha);
    expect(pair.method, 'V60');
    expect(pair.scores.first, (
      id: a,
      name: 'Daily',
      brews: 3,
      rated: 2,
      average: 8.5,
    ));
    expect(pair.scores.last.average, 7);
    expect(
      data.byMethod.single.scores.singleWhere((s) => s.id == b).average,
      8.5,
    );
    expect(
      data.overall.scores.singleWhere((s) => s.id == b).average,
      closeTo(26 / 3, 1e-8),
    );
  });

  Finder key(String id) => find.byKey(ValueKey(id));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'used water expands on demand and opens an exact, removable history filter',
    (t) async {
      await seed();
      t.view.physicalSize = const Size(420, 1500);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      await t.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: const Locale('en'),
        ),
      );
      await t.pumpAndSettle();
      final bar = t.getRect(find.byType(NavigationBar));
      await t.tapAt(Offset(bar.left + bar.width * 2.5 / 4, bar.center.dy));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).first, 'not found');
      await t.pumpAndSettle();
      await t.tapAt(Offset(bar.left + bar.width * 3.5 / 4, bar.center.dy));
      await t.pumpAndSettle();
      await tap(t, key('equipment-selector'));
      await tap(t, find.text('Water'));
      expect(find.text('No brews'), findsOneWidget);
      expect(find.text('In your journal'), findsNWidgets(2));
      expect(key('water-stats-$a'), findsNothing);
      await tap(t, find.byKey(PageStorageKey('water-journal-$a')));
      expect(key('water-stats-$a'), findsOneWidget);
      expect(find.text('8.5'), findsOneWidget);
      expect(find.text('2 rated'), findsOneWidget);
      await tap(t, key('water-brews-$a'));
      expect(key('history-active-water'), findsOneWidget);
      expect(find.byType(Card), findsNWidgets(3));
      expect(
        t.widget<IconButton>(key('history-show-archived')).isSelected,
        isTrue,
      );
      await tap(t, key('history-filter-button'));
      await tap(t, key('history-water-filter'));
      await tap(t, find.text('Light').last);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(
        t
            .widget<InputChip>(key('history-active-water'))
            .deleteButtonTooltipMessage,
        contains('Light'),
      );
      t.widget<InputChip>(key('history-active-water')).onDeleted!();
      await t.pumpAndSettle();
      expect(key('history-active-water'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'water comparison follows the selected stats range and separates methods',
    (t) async {
      await seed();
      await t.pumpWidget(
        localizedApp(
          home: StatsPage(
            coffees: await db.select(db.coffees).get(),
            brews: await repo.reads.analytics(),
            components: const [],
            methods: const [],
            remainingGrams: 0,
            frozenGrams: 0,
            now: today,
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(
        t,
        find.descendant(of: key('stats-tabs'), matching: find.text('Brews')),
      );
      await tap(t, key('stats-water-results'));
      expect(find.text('Alpha'), findsOneWidget);
      expect(find.text('8.5 / 10'), findsOneWidget);
      expect(find.text('7 / 10'), findsOneWidget);
      await tap(t, key('water-view-method'));
      expect(find.text('8.5 / 10'), findsNWidgets(2));
      await tap(t, key('water-view-overall'));
      expect(find.text('8.67 / 10'), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      await tap(t, key('stats-range-week'));
      expect(key('stats-water-results'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}

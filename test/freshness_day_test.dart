import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_data.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/ui/beans/freshness_widgets.dart';
import 'package:holybeans/ui/beans/live_freshness_section.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  testWidgets('choosing a frozen bag shows its own paused age', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final coffee = await repo.createCoffee(
      name: 'Roasts',
      roaster: 'R',
      roastDate: '2026-03-01',
      initialGrams: 250,
    );
    final second = await repo.coffees.saveBag(
      coffee,
      requestId: 'frozen-b',
      roastDate: '2026-03-04',
      purchaseDate: null,
      grams: 100,
      priceCents: 500,
      freezeGrams: 100,
      frozenDate: '2026-03-06',
    );
    final undated = await repo.coffees.saveBag(
      coffee,
      requestId: 'undated',
      roastDate: null,
      purchaseDate: null,
      grams: 100,
      priceCents: null,
    );
    final data = JournalData(
      coffees: await repo.allCoffees(),
      lots: await repo.allLots(),
      brews: [],
      components: [],
    );
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: SingleChildScrollView(
            child: LiveFreshnessSection(
              data: data,
              coffee: data.coffees.single,
              lots: data.lots,
              allLots: data.lots,
              methods: const [],
              frozenAge: null,
              portions: await repo.frozenPortionsForLot(second),
              now: DateTime(2026, 3, 10),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    int day() => tester
        .widget<FreshnessSection>(find.byType(FreshnessSection))
        .freshness
        .day;
    Future<void> choose(String bag) async {
      await tester.tap(find.byKey(const ValueKey('freshness-bag')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining(bag).last);
      await tester.pumpAndSettle();
    }

    expect(day(), 9);
    await choose(undated);
    expect(find.text('No roast date'), findsOneWidget);
    expect(find.byType(FreshnessSection), findsNothing);
    await choose(second);
    expect(find.text('No roast date'), findsNothing);
    expect(day(), 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('freshness reuses the same day and refreshes on the next day', (
    tester,
  ) async {
    final db = memoryDatabase();
    await JournalRepository(
      db,
    ).createCoffee(name: 'Fixture', roaster: 'Test', roastDate: '2026-03-01');
    final data = JournalData(
      coffees: await db.select(db.coffees).get(),
      brews: const [],
      lots: await db.select(db.coffeeLots).get(),
      components: const [],
    );
    final now = ValueNotifier(DateTime(2026, 3, 10));
    addTearDown(() async {
      now.dispose();
      await db.close();
    });
    await tester.pumpWidget(
      localizedApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ValueListenableBuilder(
              valueListenable: now,
              builder: (_, date, _) => LiveFreshnessSection(
                data: data,
                coffee: data.coffees.single,
                lots: [...data.lots],
                allLots: data.lots,
                methods: const [],
                frozenAge: null,
                now: date,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    FreshnessSection section() => tester.widget(find.byType(FreshnessSection));
    final first = section().freshness;
    expect(first.day, 9);
    now.value = DateTime(2026, 3, 10, 23, 59);
    await tester.pump();
    expect(section().freshness, same(first));
    now.value = DateTime(2026, 3, 11);
    await tester.pump();
    expect(section().freshness.day, 10);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

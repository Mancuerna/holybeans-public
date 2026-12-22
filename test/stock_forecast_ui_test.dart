import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/stock_forecast.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/home/stock_forecast_page.dart';
import 'package:holybeans/ui/stats/stats_charts.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  Finder key(String value) => find.byKey(ValueKey(value));
  testWidgets('Available opens a forecast from actual stock and saved doses', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final id = await repo.createCoffeeWithComponents(
      name: 'Test',
      roaster: 'R',
      components: const [],
      initialGrams: 250,
    );
    final lot = (await repo.coffeeLots(id)).single.id;
    final now = DateTime.now();
    await repo.createBrew(
      coffeeId: id,
      lotId: lot,
      methodName: 'V60',
      doseGrams: 25,
      brewedAt: DateTime(now.year, now.month, now.day - 1, 12),
    );
    await repo.freezeCoffee(
      lotId: lot,
      grams: 100,
      frozenDate: now.toIso8601String().substring(0, 10),
    );
    await tester.pumpWidget(
      HolyBeansApp(
        services: AppServices(database: db),
        initialLocale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
    final tile = key('home-available');
    await tester.scrollUntilVisible(
      tile,
      150,
      scrollable: verticalScrollable(find.byType(HolyBeansApp)),
    );
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Coffee forecast'), findsOneWidget);
    expect(find.text('25 g/day'), findsOneWidget);
    expect(find.text('≈ 5 days'), findsOneWidget);
    await tester.tap(key('forecast-frozen'));
    await tester.pumpAndSettle();
    expect(find.text('≈ 9 days'), findsOneWidget);
    expect((await repo.coffeeLots(id)).single.remainingGrams, 125);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets(
      'Spanish forecast scrubs and switches periods at scale $scale',
      (tester) async {
        tester.view.physicalSize = const Size(350, 820);
        tester.view.devicePixelRatio = 1;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        var reads = 0;
        final now = DateTime(2026, 12, 22);
        await tester.pumpWidget(
          localizedApp(
            locale: const Locale('es'),
            home: StockForecastPage(
              now: now,
              available: 420,
              frozen: 280,
              incomplete: false,
              load: () async {
                reads++;
                return consumptionHistory(now, [
                  for (var i = 1; i <= 30; i++)
                    (
                      at: DateTime(2026, 12, 22 - i),
                      grams: i <= 7
                          ? 35.0
                          : i == 30
                          ? 45.0
                          : 25.0,
                    ),
                ]);
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('28 g/día'), findsOneWidget);
        expect(find.text('≈ 15 días'), findsOneWidget);
        await tester.tap(key('forecast-period-7'));
        await tester.pumpAndSettle();
        expect(find.text('35 g/día'), findsOneWidget);
        expect(find.text('≈ 12 días'), findsOneWidget);
        final curve = key('forecast-curve');
        await tester.ensureVisible(curve);
        await tester.pumpAndSettle();
        await tester.tap(curve);
        await tester.pump();
        String value() => tester.widget<Text>(key('forecast-remaining')).data!;
        expect(value(), '210 g');
        await tester.drag(curve, const Offset(220, 0));
        await tester.pumpAndSettle();
        expect(value(), '0 g');
        final bars = key('forecast-consumption');
        await tester.scrollUntilVisible(
          bars,
          120,
          scrollable: verticalScrollable(find.byType(StockForecastPage)),
        );
        expect(tester.widget<StatsBarChart>(bars).bars, hasLength(7));
        expect(reads, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('missing stock and doses do not produce a projection', (
    tester,
  ) async {
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('en'),
        home: StockForecastPage(
          now: DateTime(2026),
          available: 50,
          frozen: 0,
          incomplete: true,
          load: () async => [
            (date: DateTime.utc(2025, 12, 31), grams: 0.0, missing: 1),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('missing bag weights'), findsOneWidget);
    expect(find.textContaining('One brew'), findsOneWidget);
    expect(key('forecast-frozen'), findsNothing);
    expect(key('forecast-curve'), findsNothing);
  });
}

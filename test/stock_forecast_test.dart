import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/stock_forecast.dart';

import 'helpers/test_database.dart';

void main() {
  final now = DateTime(2026, 3, 31, 10);
  StockDose dose(int age, double? grams) =>
      (at: DateTime(now.year, now.month, now.day - age, 12), grams: grams);

  test('short journals, calendar gaps, missing doses and multiple brews', () {
    final history = consumptionHistory(now, [
      dose(4, 15),
      dose(2, 15),
      dose(2, 10),
      dose(1, null),
      dose(0, 100),
      dose(-1, 200),
    ]);
    final f = StockForecast(history, 30, 45);
    expect(f.days.map((d) => d.grams), [15, 0, 25, 0]);
    expect(f.days.first.date, DateTime.utc(2026, 3, 27));
    expect(f.daily, 10);
    expect(f.missing, 1);
    expect(f.endDay, 5);
    expect(f.remaining(0), 45);
    expect(f.remaining(4), 5);
    expect(f.remaining(5), 0);
    expect(f.remaining(8), 0);
    expect(StockForecast(history, 7, 3).endDay, 1);
    expect(StockForecast(history, 7, 0).endDay, isNull);
  });

  test('no estimate without a complete day and positive dose in range', () {
    expect(consumptionHistory(now, [dose(0, 15)]), isEmpty);
    final f = StockForecast(
      consumptionHistory(now, [
        dose(8, 15),
        dose(1, 0),
        dose(1, double.nan),
        dose(1, -5),
      ]),
      7,
      200,
    );
    expect(f.total, 0);
    expect(f.missing, 3);
    expect(f.endDay, isNull);
    expect(StockForecast([], 30, 100).endDay, isNull);
  });

  test('indexed history counts archived shared doses at local day boundaries', () async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final id = await repo.createCoffeeWithComponents(
      name: 'Test',
      roaster: 'R',
      components: const [],
    );
    Future<String> add(DateTime at, double grams) => repo.createBrew(
      coffeeId: id,
      methodName: 'Filter',
      doseGrams: grams,
      brewedAt: at,
    );
    await add(DateTime(2025), 100);
    await add(DateTime(2026, 3, 8), 20);
    final brew = await add(DateTime(2026, 3, 24), 15);
    await db.customStatement(
      'UPDATE brews SET archived_at_ms = 1, consumed_percent = 50 WHERE id = ?',
      [brew],
    );
    await add(DateTime(2026, 3, 30, 23, 59), 20);
    await add(DateTime(2026, 3, 31), 10);
    final history = await repo.reads.stockConsumption(now);
    expect(history, hasLength(30));
    expect(history.first.date, DateTime.utc(2026, 3));
    expect(history.last.grams, 20);
    expect(StockForecast(history, 30, 55).total, 55);
    final week = StockForecast(history, 7, 55);
    expect(week.daily, 5);
    expect(week.endDay, 11);
  });
}

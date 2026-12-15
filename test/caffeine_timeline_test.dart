import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/caffeine_settings.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';

import 'helpers/test_database.dart';

void main() {
  test('bedtime is the next occurrence on the local calendar', () {
    final now = DateTime(2026, 12, 31, 20, 45);
    expect(nextBedtime(now, 21 * 60), DateTime(2026, 12, 31, 21));
    expect(nextBedtime(now, 0), DateTime(2027));
    expect(nextBedtime(now, 20 * 60 + 45), DateTime(2027, 1, 1, 20, 45));
    final night = DateTime(2026, 12, 31, 23, 50);
    final t = CaffeineTimeline(CaffeineLog([], night), 15);
    expect(t.bedtime, DateTime(2027, 1, 1, 0, 15));
    expect(t.end.isAfter(t.bedtime), isTrue);
    expect(t.at(t.bedtime), 0);
    expect(t.bedtimeWith(80), closeTo(74.43, .02));
  });

  test('carryover, exact jumps and a simulated cup keep the log unchanged', () {
    final now = DateTime(2026, 12, 14, 20);
    CaffeineDrink cup(int hoursAgo, {double? dose = 10}) => CaffeineDrink(
      at: now.subtract(Duration(hours: hoursAgo)),
      method: 'Espresso',
      coffee: 'A',
      dose: dose,
      percent: 100,
      amount: Caffeine.estimate(dose: dose, method: 'Espresso'),
    );
    final log = CaffeineLog([
      cup(0),
      cup(4),
      cup(4),
      cup(24),
      cup(48),
      cup(8, dose: null),
      cup(-1),
    ], now);
    expect(log.historyCurrentAt(now.add(const Duration(minutes: 59))), isTrue);
    expect(log.historyCurrentAt(now.add(const Duration(hours: 1))), isFalse);
    expect(
      log.historyCurrentAt(now.subtract(const Duration(minutes: 1))),
      isFalse,
    );
    expect(
      CaffeineLog([], now).historyCurrentAt(DateTime(2026, 12, 15)),
      isFalse,
    );
    final t = CaffeineTimeline(log, 0, extraMg: 100);
    final peak = now.subtract(const Duration(hours: 4));
    expect(t.peaks, [peak, now]);
    expect(t.doseAt(peak), 160);
    expect(t.at(t.start), 40);
    expect(t.estimatesAt(t.start).low, 20);
    expect(t.estimatesAt(t.start).high, closeTo(56.57, .01));
    expect(
      t.at(peak.subtract(const Duration(milliseconds: 1))),
      closeTo(2.5, .001),
    );
    expect(t.at(peak, simulated: true), 162.5);
    expect(t.estimatesAt(peak, simulated: true).low, 160 + 80 / 1024);
    expect(t.estimatesAt(peak, simulated: true).high, closeTo(174.14, .01));
    final remaining = t.estimatesAt(now);
    expect(remaining.low, 80 + 160 / 4 + 80 / 4096);
    expect(remaining.high, closeTo(203.14, .01));
    final simulated = t.estimatesAt(t.bedtime, simulated: true);
    expect(simulated.low, (remaining.low + 100) / 4);
    expect(simulated.high, closeTo(214.35, .01));
    expect(t.at(now), 161.25);
    expect(t.at(now, simulated: true), 261.25);
    expect(t.at(t.bedtime), 80.625);
    expect(t.at(t.bedtime, simulated: true), 130.625);
    expect(t.bedtimeWith(100), 130.625);
    expect(log.missingRecent, 1);
    expect(log.today.total.mg, 240);
    expect(log.remaining, 161.25);
  });

  test(
    'bedtime survives reopening and damaged settings fall back safely',
    () async {
      final dir = await Directory.systemTemp.createTemp('hb-bed-');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/bedtime.json');
      final settings = CaffeineSettings(file);
      expect(await settings.load(), CaffeineSettings.defaultBedtime);
      await settings.save(0);
      expect(await CaffeineSettings(file).load(), 0);
      await settings.save(1439);
      expect(await CaffeineSettings(file).load(), 1439);
      for (final broken in [
        '{',
        '{"bedtime":1440}',
        '{"bedtime":-1}',
        '{"bedtime":"0"}',
      ]) {
        await file.writeAsString(broken);
        expect(await settings.load(), CaffeineSettings.defaultBedtime);
      }
    },
  );

  test(
    'older favourites use bean blend, category and yield for a whole cup',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final queries = JournalQueries(repo);
      final coffee = await repo.insertCoffee(
        const CoffeeEntryInput(
          name: 'Blend',
          roaster: '',
          initialGrams: 1000,
          components: [],
          robustaPercent: 50,
          decafPercent: 20,
        ),
      );
      final lot = (await repo.coffeeLots(coffee.id)).single;
      final method = await repo.createMethod(
        name: 'Lever',
        category: 'espresso',
      );
      final now = DateTime(2026, 12, 14, 19);
      Future<String> cup(int days, {double? dose = 10}) async =>
          (await repo.saveBrewWithOutcome(
            BrewInput(
              coffeeId: coffee.id,
              lotId: lot.id,
              methodId: method,
              methodName: 'Lever',
              doseGrams: dose,
              beverageGrams: 30,
              consumedPercent: 25,
              brewedAt: now.subtract(Duration(days: days)),
            ),
          )).id;
      final old = await cup(40);
      await repo.setBrewFavorite(old, favorite: true);
      for (var day = 1; day <= 31; day++) {
        await cup(day);
      }
      await cup(-1, dose: 12);
      final archived = await cup(0, dose: 13);
      await repo.setBrewArchived(archived, archived: true);
      await cup(0, dose: null);
      final recipes = await queries.caffeineRecipes(now);
      expect(recipes, hasLength(31));
      expect(recipes.first.favorite, isTrue);
      expect(recipes.first.method, 'Lever');
      expect(recipes.every((r) => r.dose == 10), isTrue);
      expect(
        recipes.first.amount.mg,
        closeTo((9.5 * 1.35 * .8 + .3 * .2) * 10, .001),
      );
      expect((await repo.brew(old))!.consumedPercent, 25);
    },
  );
}

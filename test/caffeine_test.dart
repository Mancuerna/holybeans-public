import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_mutations.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/ui/brews/brew_draft.dart';

import 'helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('espresso ratio is interpolated, bounded and based on drink weight', () {
    double shot(double? grams) => Caffeine.estimate(
      dose: 18,
      method: 'Machine',
      category: 'espresso',
      beverage: grams,
    )!.mg;
    expect(shot(18), 108);
    expect(shot(27), 126);
    expect(shot(null), 144);
    expect(shot(36), 144);
    expect(shot(54), 171);
    expect(shot(250), 171);
    expect(Caffeine.estimate(dose: 18, method: 'V60')!.mg, 162);
    expect(Caffeine.estimate(dose: null, method: 'V60'), isNull);
    expect(
      Caffeine.estimate(dose: null, method: 'V60', consumedPercent: 0)!.mg,
      0,
    );
    expect(
      Caffeine.estimate(dose: 18, method: 'V60', decafPercent: 100)!.mg,
      closeTo(5.4, .001),
    );
    expect(
      Caffeine.estimate(dose: 18, method: 'V60', robustaPercent: 100)!.mg,
      closeTo(275.4, .001),
    );
    expect(
      () => BrewInput(
        coffeeId: 'c',
        methodName: 'm',
        consumedPercent: 101,
      ).validate(),
      throwsArgumentError,
    );
  });

  test(
    'local days, incomplete recipes, decay over midnight and future entries',
    () {
      final now = DateTime(2026, 12, 14, 2);
      CaffeineDrink cup(int hoursAgo, {int percent = 100, double? dose = 10}) =>
          CaffeineDrink(
            at: now.subtract(Duration(hours: hoursAgo)),
            coffee: 'A',
            method: 'V60',
            dose: dose,
            percent: percent,
            amount: Caffeine.estimate(
              dose: dose,
              method: 'V60',
              consumedPercent: percent,
            ),
          );
      final log = CaffeineLog([
        cup(-1),
        cup(0, percent: 0),
        cup(1, dose: null),
        cup(2, percent: 50),
        cup(4),
        cup(48),
      ], now);
      expect(log.today.drinks.length, 3);
      expect(log.today.total.mg, 45);
      expect(log.today.missing, 1);
      expect(log.today.last!.hour, 1);
      expect(log.remaining, closeTo(45 + 31.82, 0.01));
      expect(log.average(7), closeTo(225 / 7, 0.001));
      expect(log.average(30), 7.5);
      expect(log.usualLastMinute, 120);
      expect(CaffeineLog.residual(80, const Duration(hours: 8)), 20);
    },
  );

  test(
    'blends, portion and goal survive a backup, stock uses the whole dose',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final queries = JournalQueries(repo);
      final first = await repo.insertCoffee(
        const CoffeeEntryInput(
          name: 'R',
          roaster: '',
          initialGrams: 50,
          components: [],
          robustaPercent: 80,
        ),
      );
      final second = await repo.insertCoffee(
        const CoffeeEntryInput(
          name: 'D',
          roaster: '',
          initialGrams: 50,
          components: [],
          isDecaf: true,
        ),
      );
      final blend = await repo.blends.create('Half', {
        (await repo.coffeeLots(first.id)).single.id: 20,
        (await repo.coffeeLots(second.id)).single.id: 20,
      });
      final lot = (await repo.coffeeLots(blend.id)).single;
      final now = DateTime(2026, 12, 14, 12);
      final saved = await repo.saveBrewWithOutcome(
        BrewInput(
          coffeeId: blend.id,
          lotId: lot.id,
          methodName: 'V60',
          consumedPercent: 50,
          doseGrams: 20,
          brewedAt: now,
        ),
      );
      await JournalMutations(repo).saveCaffeineGoal(250);
      final backup = JournalBackup(db);
      final source = await backup.exportJson();
      await JournalMutations(repo).saveCaffeineGoal(null);
      await backup.restoreJson(source);
      expect(await queries.watchCaffeineGoal().first, 250);
      expect((await repo.coffeeLot(lot.id))!.remainingGrams, 20);
      final brew = await repo.brew(saved.id);
      expect(brew!.consumedPercent, 50);
      final edit = BrewDraft(existing: brew);
      final repeat = BrewDraft(seed: brew, repeat: true);
      expect(edit.consumedPercent, 50);
      expect(repeat.consumedPercent, 100);
      edit.dispose();
      repeat.dispose();
      final drinks = await queries.watchCaffeine(since: now).first;
      expect(drinks.single.amount!.mg, closeTo((9 * 1.56 + 0.3) * 5, .001));
      final decoded = jsonDecode(source) as Map<String, dynamic>;
      decoded['data']['brews'][0]['consumedPercent'] = -1;
      await expectLater(
        backup.restoreJson(jsonEncode(decoded)),
        throwsFormatException,
      );
      expect((await repo.brew(saved.id))!.consumedPercent, 50);
    },
  );
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/bean_exchange.dart';
import 'package:holybeans/data/repositories/brew_csv.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/journal_data.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/cupping.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/ui/home/home_stock_data.dart';

import 'helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late String coffee;
  late CoffeeLot original;
  setUp(() async {
    db = memoryDatabase();
    repo = JournalRepository(db);
    coffee = await repo.createCoffee(
      name: 'Sanyu',
      roaster: 'R',
      initialGrams: 250,
      paidPriceCents: 1200,
    );
    original = (await repo.coffeeLots(coffee)).single;
  });
  tearDown(() => db.close());

  Future<String> purchase({String id = 'second', int? cents = 1600}) =>
      repo.coffees.saveBag(
        coffee,
        requestId: id,
        roastDate: '2026-11-25',
        purchaseDate: '2026-12-01',
        grams: 250,
        priceCents: cents,
      );

  test(
    'purchase retries check the original freeze even after thaw and restore',
    () async {
      Future<String> save(double? grams, [String date = '2026-01-01']) =>
          repo.coffees.saveBag(
            coffee,
            requestId: 'retry',
            roastDate: null,
            purchaseDate: null,
            grams: 250,
            priceCents: 1000,
            freezeGrams: grams,
            frozenDate: grams == null ? null : date,
          );
      final lot = await save(50);
      expect(await save(50), lot);
      await expectLater(save(125), throwsStateError);
      await expectLater(save(null), throwsStateError);
      await expectLater(save(50, '2026-01-02'), throwsStateError);
      expect((await repo.frozenPortionsForLot(lot)).single.remainingGrams, 50);
      expect((await repo.coffeeLot(lot))!.remainingGrams, 200);
      await repo.thawCoffee(
        (await repo.frozenPortionsForLot(lot)).single.id,
        20,
      );
      final backup = JournalBackup(db);
      await backup.restoreJson(await backup.exportJson());
      expect(await save(50), lot);
      await expectLater(save(30), throwsStateError);
      expect((await repo.frozenPortionsForLot(lot)).single.remainingGrams, 30);
      expect((await repo.coffeeLot(lot))!.remainingGrams, 220);
    },
  );

  test('repurchase leaves old brews independently archived and returns doses to their original bag', () async {
    final brew = await repo.createBrew(
      coffeeId: coffee,
      lotId: original.id,
      methodName: 'Filter',
      doseGrams: 18,
    );
    await repo.setCoffeeArchived(coffee, archived: true);
    final archived = (await repo.brew(brew))!;
    final second = await repo.coffees.saveBag(
      coffee,
      requestId: 'again',
      roastDate: null,
      purchaseDate: null,
      priceCents: 1600,
      grams: 250,
      reactivate: true,
    );
    expect((await repo.coffee(coffee))!.archivedAtMs, isNull);
    expect((await repo.brew(brew))!.archivedAtMs, archived.archivedAtMs);
    expect((await repo.brew(brew))!.archivedByCoffee, false);
    await repo.setCoffeeArchived(coffee, archived: true);
    await repo.setCoffeeArchived(coffee, archived: false);
    expect((await repo.brew(brew))!.archivedAtMs, archived.archivedAtMs);
    await repo.setBrewArchived(brew, archived: false);
    await repo.deleteBrew(brew);
    expect((await repo.coffeeLot(original.id))!.remainingGrams, 250);
    expect((await repo.coffeeLot(second))!.remainingGrams, 250);
  });

  test(
    'home shows zero complete doses across three partly empty bags',
    () async {
      final second = await purchase();
      final third = await purchase(id: 'third');
      for (final id in [original.id, second, third]) {
        await repo.adjustStock(
          coffeeId: coffee,
          lotId: id,
          reason: 'correction',
          grams: 12,
        );
      }
      final stock = homeStockData(
        JournalData(
          coffees: await repo.allCoffees(),
          brews: [],
          lots: await repo.allLots(),
          components: [],
        ),
        [],
      );
      expect(stock.freshTotal, 36);
      expect(stock.low.single.doses, 0);
    },
  );

  test('cards and spreadsheet use the price of the chosen bag', () async {
    final second = await purchase();
    final lots = await repo.coffeeLots(coffee);
    final owner = (await repo.coffee(coffee))!;
    for (final lot in lots) {
      final card = sharedBeanFromCoffee(owner, [], lots, selected: lot);
      expect(card.bagGrams, 250);
      expect(card.priceCents, lot.id == second ? 1600 : 1200);
      await repo.createBrew(
        coffeeId: coffee,
        lotId: lot.id,
        doseGrams: 10,
        methodName: 'Filter',
      );
    }
    final csv = brewsCsv(
      brews: await repo.allBrews(),
      coffees: [owner],
      lots: lots,
    );
    expect(csv, contains(',0.64,'));
    expect(csv, contains(',0.48,'));
  });

  test(
    'mixing the last grams of one bag leaves its sibling coffee active',
    () async {
      final second = await purchase();
      final other = await repo.createCoffee(
        name: 'Other',
        roaster: 'R',
        initialGrams: 8,
      );
      final otherBag = (await repo.coffeeLots(other)).single;
      final mix = await repo.blends.create('Ends', {
        second: 250,
        otherBag.id: 8,
      });
      expect(mix.empty.map((coffee) => coffee.id), [other]);
      await repo.blends.archiveEmpty({coffee: 7, other: 8});
      expect((await repo.coffee(coffee))!.archivedAtMs, isNull);
      expect((await repo.coffeeLot(original.id))!.remainingGrams, 250);
      expect((await repo.coffeeLot(second))!.remainingGrams, 0);
      expect((await repo.coffeeLots(mix.id)).single.remainingGrams, 258);
    },
  );

  test(
    'moving a frozen brew between two bags of the same coffee is reversible',
    () async {
      final second = await purchase();
      final a = await repo.freezeCoffee(
        lotId: original.id,
        grams: 18,
        frozenDate: '2026-11-25',
      );
      final b = await repo.freezeCoffee(
        lotId: second,
        grams: 17,
        frozenDate: '2026-12-01',
      );
      final id = await repo.createBrew(
        coffeeId: coffee,
        lotId: original.id,
        methodName: 'Filter',
        doseGrams: 18,
        frozenSource: FrozenBrewSource(
          portionId: a,
          lotId: original.id,
          grams: 18,
        ),
      );
      Future<void> move(double grams) async {
        await repo.saveBrewWithOutcome(
          BrewInput(
            coffeeId: coffee,
            lotId: second,
            methodName: 'Filter',
            doseGrams: grams,
            doseSourceCorrection: (portionId: b),
          ),
          id: id,
        );
      }

      await expectLater(move(18), throwsStateError);
      expect((await repo.brew(id))!.frozenPortionId, a);
      await move(17);
      await move(17);
      expect(
        (await repo.frozenPortionsForLot(original.id)).single.remainingGrams,
        18,
      );
      expect(
        (await repo.frozenPortionsForLot(second)).single.remainingGrams,
        0,
      );
      await repo.deleteBrew(id);
      expect(
        (await repo.frozenPortionsForLot(second)).single.remainingGrams,
        17,
      );
      expect((await repo.coffeeLot(original.id))!.remainingGrams, 232);
      expect((await repo.coffeeLot(second))!.remainingGrams, 233);
    },
  );

  test('a draft protects its bag and each cupping cup consumes its selected bag once', () async {
    final b = await purchase();
    final draft =
        CuppingDraft(
            cups: [
              CuppingCupDraft(coffeeId: coffee, lotId: original.id),
              CuppingCupDraft(coffeeId: coffee, lotId: b),
            ],
          )
          ..phase = CuppingPhase.tasting
          ..startedAtMs = 1000
          ..brokenAtMs = 241000
          ..tastingAtMs = 721000;
    for (final cup in draft.cups) {
      cup.rating = 8;
      cup.scores = [1, 2, 3, 4, 5];
    }
    final session = await repo.createCuppingSession(draft);
    await expectLater(
      repo.coffees.deleteUnusedBag((await repo.coffeeLot(b))!),
      throwsA(isA<OpenCuppingException>()),
    );
    final ids = await repo.finishCupping(session, draft);
    expect(await repo.finishCupping(session, draft), ids);
    expect((await repo.coffeeLot(original.id))!.remainingGrams, 239);
    expect((await repo.coffeeLot(b))!.remainingGrams, 239);
    expect((await repo.brew(ids.last))!.lotId, b);
  });

  test(
    'failed initial freeze rolls back purchase and coffee reactivation',
    () async {
      await repo.setCoffeeArchived(coffee, archived: true);
      await expectLater(
        repo.coffees.saveBag(
          coffee,
          requestId: 'fail',
          roastDate: null,
          purchaseDate: null,
          grams: 10,
          priceCents: 0,
          reactivate: true,
          freezeGrams: 18,
          frozenDate: '2026-12-01',
        ),
        throwsStateError,
      );
      expect((await repo.coffee(coffee))!.archivedAtMs, isNotNull);
      expect(await repo.coffeeLot('fail'), isNull);
      expect((await repo.coffeeLot(original.id))!.remainingGrams, 250);
    },
  );

  test(
    'stale bag edits cannot overwrite a waste movement or erase its history',
    () async {
      final b = await purchase();
      final stale = (await repo.coffeeLot(b))!;
      final waste = await repo.adjustStock(
        coffeeId: coffee,
        lotId: b,
        reason: 'waste',
        grams: 4,
      );
      await expectLater(
        repo.coffees.saveBag(
          coffee,
          previous: stale,
          requestId: b,
          roastDate: stale.roastDate,
          purchaseDate: stale.purchaseDate,
          grams: 260,
          priceCents: 1000,
        ),
        throwsStateError,
      );
      await repo.undoStockAdjustment(waste);
      await expectLater(
        repo.coffees.deleteUnusedBag((await repo.coffeeLot(b))!),
        throwsStateError,
      );
      expect((await repo.coffeeLot(b))!.remainingGrams, 250);
      final unused = await purchase(id: 'unused');
      await repo.coffees.deleteUnusedBag((await repo.coffeeLot(unused))!);
      expect(await repo.coffeeLot(unused), isNull);
    },
  );

  test('buying another roast isolates gifts, frozen returns and cup costs across a restore', () async {
    final portion = await repo.freezeCoffee(
      lotId: original.id,
      grams: 18,
      frozenDate: '2026-11-24',
    );
    await repo.adjustStock(
      coffeeId: coffee,
      lotId: original.id,
      reason: 'correction',
      grams: 10,
    );
    final second = await purchase();
    expect(await purchase(), second);
    final gift = await repo.adjustStock(
      coffeeId: coffee,
      lotId: second,
      reason: 'gift',
      grams: 30,
    );
    final brew = await repo.createBrew(
      coffeeId: coffee,
      lotId: original.id,
      methodName: 'Filter',
      doseGrams: 18,
      frozenSource: FrozenBrewSource(
        portionId: portion,
        lotId: original.id,
        grams: 18,
      ),
    );
    final prices = pricePerKgByCoffee([
      (await repo.coffee(coffee))!,
    ], await repo.coffeeLots(coffee));
    expect(brewCost((await repo.brew(brew))!, prices), closeTo(0.864, 1e-10));
    expect(sourcePrice(prices, coffee, second), 64);
    final backup = JournalBackup(db);
    final data = await backup.exportJson();
    await backup.restoreJson(data);
    expect(
      jsonDecode(await backup.exportJson())['data'],
      jsonDecode(data)['data'],
    );
    await repo.deleteBrew(brew);
    expect((await repo.coffeeLot(original.id))!.remainingGrams, 10);
    expect(
      (await repo.frozenPortionsForLot(original.id)).single.remainingGrams,
      18,
    );
    expect((await repo.coffeeLot(second))!.remainingGrams, 220);
    await repo.undoStockAdjustment(gift);
    await repo.undoStockAdjustment(gift);
    expect((await repo.coffeeLot(second))!.remainingGrams, 250);
  });

  test(
    'unknown and free purchases keep legacy aggregate pricing intact',
    () async {
      await db
          .into(db.coffeeLots)
          .insert(
            CoffeeLot(
              id: 'legacy',
              coffeeId: coffee,
              initialGrams: 250,
              createdAtMs: 0,
              updatedAtMs: 0,
            ),
          );
      final unknown = await purchase(cents: null);
      final free = await purchase(id: 'free', cents: 0);
      final prices = pricePerKgByCoffee([
        (await repo.coffee(coffee))!,
      ], await repo.coffeeLots(coffee));
      expect(sourcePrice(prices, coffee, null), 24);
      expect(sourcePrice(prices, coffee, original.id), 24);
      expect(sourcePrice(prices, coffee, unknown), isNull);
      expect(sourcePrice(prices, coffee, free), 0);
      await repo.adjustStock(
        coffeeId: coffee,
        lotId: unknown,
        reason: 'correction',
        grams: 120,
      );
      expect((await repo.coffeeLot('legacy'))!.remainingGrams, isNull);
      await expectLater(
        repo.adjustStock(
          coffeeId: coffee,
          lotId: unknown,
          reason: 'gift',
          grams: 121,
        ),
        throwsA(isA<StockAdjustmentException>()),
      );
      expect((await repo.coffeeLot(unknown))!.remainingGrams, 120);
      expect((await repo.coffeeLot(free))!.remainingGrams, 250);
    },
  );
}

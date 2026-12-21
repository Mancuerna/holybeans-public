import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';

import 'helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late Directory dir;
  late Map<String, Object?> bean;
  late List<Map<String, Object?>> brews;
  late List<Map<String, Object?>> beans;

  setUp(() {
    db = memoryDatabase();
    addTearDown(db.close);
    repo = JournalRepository(db);
    dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    bean = {
      'uuid': 'a',
      'name': 'Natural',
      'createdAt': '2026-01-01',
      'initialWeightGrams': 100,
    };
    beans = [bean];
    brews = [];
  });

  void addBrew() => brews.add({
    'uuid': 'brew-${brews.length}',
    'beanUuid': 'a',
    'coffeeWeightGrams': 18,
    'timestamp': '2026-01-02',
  });

  Future<BqImportPlan> preview() async {
    final file = File('${dir.path}/backup.json')
      ..writeAsStringSync(
        jsonEncode({
          'metadata': {'backupVersion': '1.0'},
          'beans': beans,
          'homeBrews': brews,
        }),
      );
    final journal = await repo.beanstats.beanconquerorJournal();
    return BeanstatsBackup.read((file, dir, journal, DateTime.utc(2026))).plan;
  }

  Future<void> save() async {
    await repo.beanstats.importBeanconqueror(await preview());
  }

  Future<String> purchase(String id) => repo.coffees.saveBag(
    id,
    requestId: 'repurchase',
    roastDate: null,
    purchaseDate: null,
    priceCents: null,
    grams: 250,
    reactivate: true,
  );

  test('late history after repurchase can be restored independently', () async {
    bean['isArchived'] = true;
    addBrew();
    await save();
    final original = await db.select(db.coffeeLots).getSingle();
    final id = original.coffeeId;
    final second = await purchase(id);
    addBrew();
    await save();
    expect((await preview()).isEmpty, isTrue);
    final backup = JournalBackup(db);
    await backup.restoreJson(await backup.exportJson());
    final history = await db.select(db.brews).get();
    expect(history, hasLength(2));
    await repo.setCoffeeArchived(id, archived: true);
    await repo.setCoffeeArchived(id, archived: false);
    for (final brew in history) {
      expect(brew.archivedAtMs, original.archivedAtMs);
      expect(brew.archivedByCoffee, isFalse);
      expect((await repo.brew(brew.id))!.archivedAtMs, original.archivedAtMs);
      await repo.setBrewArchived(brew.id, archived: false);
    }
    expect((await repo.coffeeLots(id)).single.id, second);
    expect((await repo.coffeeLot(original.id))!.remainingGrams, 64);
    expect((await repo.coffeeLot(second))!.remainingGrams, 250);
  });

  for (final archivedHere in [true, false]) {
    test('new brews respect a local archive choice of $archivedHere', () async {
      bean['isArchived'] = !archivedHere;
      await save();
      final id = (await db.select(db.coffees).getSingle()).id;
      await repo.setCoffeeArchived(id, archived: archivedHere);
      addBrew();
      await save();
      final brew = await db.select(db.brews).getSingle();
      expect(brew.archivedAtMs, (await repo.coffee(id))!.archivedAtMs);
      expect(brew.archivedByCoffee == true, archivedHere);
      if (archivedHere) {
        await repo.setCoffeeArchived(id, archived: false);
        expect((await repo.brew(brew.id))!.archivedAtMs, isNull);
      }
      expect((await repo.coffeeLots(id)).single.remainingGrams, 82);
      expect((await preview()).isEmpty, isTrue);
    });
  }

  test('a moved brew follows its new owner in either direction', () async {
    beans.add({...bean, 'uuid': 'b', 'name': 'Washed', 'isArchived': true});
    addBrew();
    await save();
    for (final target in ['b', 'a']) {
      brews.single['beanUuid'] = target;
      await save();
      final brew = await db.select(db.brews).getSingle();
      final owner = (await repo.coffee(brew.coffeeId))!;
      expect(owner.name, target == 'b' ? 'Washed' : 'Natural');
      expect(brew.archivedAtMs, owner.archivedAtMs);
      expect(brew.archivedByCoffee == true, target == 'b');
      expect((await repo.coffeeLot(brew.lotId!))!.remainingGrams, 82);
    }
  });

  test('an unchanged backup respects manual restore then archive', () async {
    bean['isArchived'] = true;
    await save();
    final id = (await db.select(db.coffees).getSingle()).id;
    await repo.setCoffeeArchived(id, archived: false);
    await repo.setCoffeeArchived(id, archived: true);
    expect((await preview()).isEmpty, isTrue);
  });

  test(
    'an archive alone does not invalidate undo of a measured balance',
    () async {
      bean.remove('initialWeightGrams');
      await save();
      final id = (await db.select(db.coffees).getSingle()).id;
      final measurement = await repo.adjustStock(
        coffeeId: id,
        reason: 'correction',
        grams: 42,
      );
      bean['isArchived'] = true;
      await save();
      await repo.setCoffeeArchived(id, archived: false);
      await repo.undoStockAdjustment(measurement);
      expect(await repo.coffeeStockBalance(id), isNull);
    },
  );

  test('a partial import inherits the archive of an omitted coffee', () async {
    bean['isArchived'] = true;
    await save();
    final owner = await db.select(db.coffees).getSingle();
    beans.clear();
    addBrew();
    await save();
    final brew = await db.select(db.brews).getSingle();
    expect(brew.archivedAtMs, owner.archivedAtMs);
    expect(brew.archivedByCoffee, isTrue);
    await repo.setCoffeeArchived(owner.id, archived: false);
    expect((await repo.brew(brew.id))!.archivedAtMs, isNull);
  });

  test('a waste adjustment alone can be reversed after buying again', () async {
    await save();
    final original = await db.select(db.coffeeLots).getSingle();
    final waste = await repo.adjustStock(
      coffeeId: original.coffeeId,
      lotId: original.id,
      reason: 'waste',
      grams: 5,
    );
    bean['isArchived'] = true;
    await save();
    await purchase(original.coffeeId);
    await repo.undoStockAdjustment(waste);
    expect((await repo.coffeeLot(original.id))!.remainingGrams, 100);
    expect((await repo.coffeeLot('repurchase'))!.remainingGrams, 250);
  });

  test('choosing source stock still retires the original purchase', () async {
    await save();
    final original = await db.select(db.coffeeLots).getSingle();
    final id = original.coffeeId;
    await repo.freezeCoffee(
      lotId: original.id,
      grams: 20,
      frozenDate: '2026-01-02',
    );
    await purchase(id);
    bean['isArchived'] = true;
    addBrew();
    final plan = await preview();
    expect(plan.changedCoffees.single.beanstats!.conflicts, {
      BeanstatsField.stock,
    });
    await repo.beanstats.importBeanconqueror(
      plan,
      choices: {(id, BeanstatsField.stock)},
    );
    expect((await repo.coffeeLots(id)).single.id, 'repurchase');
    expect((await repo.coffeeLot(original.id))!.remainingGrams, 82);
    final brew = await db.select(db.brews).getSingle();
    expect(brew.archivedAtMs, isNotNull);
    expect(brew.archivedByCoffee, isFalse);
    expect((await preview()).isEmpty, isTrue);
  });

  for (final purchaseFirst in [true, false]) {
    test(
      'local freezer and waste remain usable with purchase first = $purchaseFirst',
      () async {
        await save();
        final original = await db.select(db.coffeeLots).getSingle();
        final id = original.coffeeId;
        final frozen = await repo.freezeCoffee(
          lotId: original.id,
          grams: 20,
          frozenDate: '2026-01-02',
        );
        final waste = await repo.adjustStock(
          coffeeId: id,
          lotId: original.id,
          reason: 'waste',
          grams: 5,
        );
        if (purchaseFirst) await purchase(id);
        bean['isArchived'] = true;
        await save();
        if (!purchaseFirst) {
          expect((await repo.coffee(id))!.archivedAtMs, isNotNull);
          await purchase(id);
        }
        expect((await repo.coffee(id))!.archivedAtMs, isNull);
        expect(await repo.coffeeLots(id), hasLength(2));
        await repo.thawCoffee(frozen, 20);
        await repo.undoStockAdjustment(waste);
        expect((await repo.coffeeLot(original.id))!.remainingGrams, 100);
        expect((await repo.coffeeLot('repurchase'))!.remainingGrams, 250);
        expect((await preview()).isEmpty, isTrue);
      },
    );
  }
}

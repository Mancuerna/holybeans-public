import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/frozen_doses.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/ui/brews/brew_dose_resolver.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'brew_frozen_save_test.dart' show ready;
import 'helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late JournalRepository repo;
  late String coffee;
  late String lot;
  late String first;
  late String second;
  late String third;
  late String method;
  late JournalBackup backup;

  Future<void> prepare({double fresh = 0}) async {
    db = memoryDatabase();
    addTearDown(db.close);
    repo = JournalRepository(db);
    backup = JournalBackup(db);
    coffee = await repo.createCoffee(
      name: 'Bean',
      roaster: 'R',
      initialGrams: 17 + fresh,
    );
    lot = (await repo.coffeeLots(coffee)).single.id;
    Future<String> freeze(double grams) =>
        repo.freezeCoffee(lotId: lot, grams: grams, frozenDate: '2026-10-19');
    first = await freeze(10);
    second = await freeze(2.5);
    third = await freeze(4.5);
    method = await repo.createMethod(name: 'V60', category: 'pourover');
  }

  FrozenBrewSource source({Map<String, double> extra = const {}}) =>
      FrozenBrewSource(
        portionId: first,
        lotId: lot,
        grams: 10,
        additional: extra,
      );

  Future<BrewFormModel> form({Brew? existing}) async {
    final model = BrewFormModel(
      services: AppServices(database: db),
      coffees: await repo.allCoffees(),
      initialCoffeeId: coffee,
      initialLotId: lot,
      initialMethodId: method,
      initialDoseGrams: existing == null ? 10 : null,
      existing: existing,
      initialFrozenSource: existing == null ? source() : null,
    );
    addTearDown(model.dispose);
    await ready(model);
    model.draft.dose.text = '16';
    return model;
  }

  Future<void> stock(double fresh, double a, double b, double c) async {
    final bag = (await repo.coffeeLot(lot))!;
    expect(bag.remainingGrams, fresh);
    expect(bag.overdrawGrams ?? 0, 0);
    final portions = await repo.frozenPortionsForLot(lot);
    expect(
      {for (final p in portions) p.id: p.remainingGrams},
      {first: a, second: b, third: c},
    );
  }

  Future<String> split() => repo.createBrew(
    coffeeId: coffee,
    lotId: lot,
    methodName: 'V60',
    doseGrams: 16,
    frozenSource: source(extra: {second: 2.5, third: 3.5}),
  );

  test(
    'thaw 10 for 16 needs an explicit choice even with enough fresh coffee',
    () async {
      await prepare(fresh: 8);
      final model = await form();
      expect(await model.save(), isNull);
      expect(await model.save(chooseFrozen: (_) async => null), isNull);
      expect(
        await model.save(
          chooseFrozen: (_) async => const DoseCompletion(fresh: 5),
        ),
        isNull,
      );
      await stock(8, 10, 2.5, 4.5);
      final result = await model.save(
        chooseFrozen: (gap) async {
          expect((gap.base, gap.needed, gap.fresh), (10, 6, 8));
          expect(
            gap.portions.map((p) => p.id),
            unorderedEquals([second, third]),
          );
          return const DoseCompletion(fresh: 6);
        },
      );
      await stock(2, 0, 2.5, 4.5);
      await repo.deleteBrew(result!.id);
      await stock(8, 10, 2.5, 4.5);
    },
  );

  test('cancel, adjust to 10 and edit back to 16 with two portions', () async {
    await prepare();
    final model = await form();
    expect(
      await model.save(
        chooseFrozen: (_) async => const DoseCompletion.adjust(),
      ),
      isNull,
    );
    expect(model.draft.dose.text, '10');
    expect(await repo.allBrews(), isEmpty);
    await stock(0, 10, 2.5, 4.5);
    final result = await model.save();
    final edit = await form(existing: await repo.brew(result!.id));
    await edit.save(
      chooseFrozen: (gap) async =>
          DoseCompletion(frozen: {second: 2.5, third: 3.5}),
    );
    await stock(0, 0, 0, 1);
    expect((await repo.brew(result.id))!.frozenDoses, {
      first: 10,
      second: 2.5,
      third: 3.5,
    });
    await repo.deleteBrew(result.id);
    await stock(0, 10, 2.5, 4.5);
  });

  test(
    'a mixed dose survives backup and a reduction returns the last grams first',
    () async {
      await prepare(fresh: 2);
      final model = await form();
      final result = await model.save(
        chooseFrozen: (_) async =>
            DoseCompletion(frozen: {second: 2.5, third: 2}, fresh: 1.5),
      );
      await stock(0.5, 0, 0, 2.5);
      final copy = await backup.exportJson();
      await repo.deleteBrew(result!.id);
      await backup.restoreJson(copy);
      final brew = (await repo.brew(result.id))!;
      final returns = await repo.brewStockReturn(brew);
      expect(returns.availableGrams, 1.5);
      expect(returns.portions.map((p) => p.grams), [10, 2.5, 2]);
      await repo.saveBrew(
        id: brew.id,
        coffeeId: coffee,
        lotId: lot,
        methodName: 'V60',
        doseGrams: 11,
      );
      await stock(2, 0, 1.5, 4.5);
      await repo.deleteBrew(result.id);
      await stock(2, 10, 2.5, 4.5);
    },
  );

  test(
    'the ledger refuses missing fresh grams, stale portions and unrelated lots',
    () async {
      await prepare();
      await expectLater(
        repo.createBrew(
          coffeeId: coffee,
          lotId: lot,
          methodName: 'V60',
          doseGrams: 16,
          frozenSource: source(),
        ),
        throwsA(isA<InsufficientBrewStock>()),
      );
      final model = await form();
      await expectLater(
        model.save(
          chooseFrozen: (_) async {
            await repo.thawCoffee(third, 2);
            return DoseCompletion(frozen: {second: 2.5, third: 3.5});
          },
        ),
        throwsA(isA<InsufficientBrewStock>()),
      );
      await stock(2, 10, 2.5, 2.5);
      final other = await repo.createCoffee(
        name: 'Other',
        roaster: 'R',
        initialGrams: 50,
      );
      final foreign = await repo.freezeCoffee(
        lotId: (await repo.coffeeLots(other)).single.id,
        grams: 20,
        frozenDate: '2026-10-01',
      );
      await expectLater(
        repo.createBrew(
          coffeeId: coffee,
          lotId: lot,
          methodName: 'V60',
          doseGrams: 16,
          frozenSource: source(extra: {foreign: 6}),
        ),
        throwsArgumentError,
      );
      expect(await repo.allBrews(), isEmpty);
      await stock(2, 10, 2.5, 2.5);
    },
  );

  test('deleting a portion preserves the other allocations', () async {
    await prepare();
    final id = await split();
    await repo.deleteFrozenPortion(second);
    await repo.deleteFrozenPortion(first);
    final brew = (await repo.brew(id))!;
    expect(brew.frozenDoses, {third: 3.5});
    await backup.restoreJson(await backup.exportJson());
    await repo.deleteBrew(id);
    expect((await repo.coffeeLot(lot))!.remainingGrams, 12.5);
    expect((await repo.frozenPortionsForLot(lot)).single.remainingGrams, 4.5);
  });

  test(
    'corrections cannot create debt, archived allocations remain reserved',
    () async {
      await prepare();
      final id = await split();
      await expectLater(
        repo.saveBrewWithOutcome(
          BrewInput(
            coffeeId: coffee,
            lotId: lot,
            methodName: 'V60',
            doseGrams: 16,
            doseSourceCorrection: (portionId: null),
          ),
          id: id,
        ),
        throwsA(isA<InsufficientBrewStock>()),
      );
      await repo.setBrewArchived(id, archived: true);
      await expectLater(
        repo.adjustStock(
          coffeeId: coffee,
          reason: 'correction',
          frozenPortionId: third,
          grams: 2,
        ),
        throwsA(isA<StockAdjustmentException>()),
      );
      await stock(0, 0, 0, 1);
      await repo.deleteBrew(id);
      await stock(0, 10, 2.5, 4.5);
    },
  );

  test('invalid split backup cannot replace the journal', () async {
    await prepare();
    await split();
    final data = jsonDecode(await backup.exportJson());
    for (final extra in [
      [
        [second, -1],
      ],
      [
        [first, 1],
      ],
      [
        [second, 1],
        [second, 1],
      ],
      [
        ['missing', 1],
      ],
      [
        [third, 4],
      ],
      [
        [second, 2.5],
        [third, 4],
      ],
    ]) {
      data['data']['brews'][0]['extraFrozenDosesJson'] = jsonEncode(extra);
      await expectLater(
        backup.restoreJson(jsonEncode(data)),
        throwsFormatException,
      );
      await stock(0, 0, 0, 1);
    }
  });

  test(
    'an old deficit neither blocks a covered brew nor increases on save',
    () async {
      await prepare();
      await repo.createBrew(
        coffeeId: coffee,
        lotId: lot,
        methodName: 'V60',
        doseGrams: 3,
      );
      expect(await repo.coffeeStockBalance(coffee), -3);
      final id = await split();
      expect(await repo.coffeeStockBalance(coffee), -3);
      await repo.deleteBrew(id);
      expect(await repo.coffeeStockBalance(coffee), -3);
      await expectLater(
        repo.createBrew(
          coffeeId: coffee,
          lotId: lot,
          methodName: 'V60',
          doseGrams: 16,
          frozenSource: source(),
        ),
        throwsA(isA<InsufficientBrewStock>()),
      );
      expect(await repo.coffeeStockBalance(coffee), -3);
    },
  );

  test('fresh coffee consumed while choosing cannot be spent twice', () async {
    await prepare(fresh: 6);
    final model = await form();
    await expectLater(
      model.save(
        chooseFrozen: (_) async {
          await repo.createBrew(
            coffeeId: coffee,
            lotId: lot,
            methodName: 'V60',
            doseGrams: 4,
          );
          return const DoseCompletion(fresh: 6);
        },
      ),
      throwsA(isA<InsufficientBrewStock>()),
    );
    await stock(2, 10, 2.5, 4.5);
    expect((await repo.allBrews()).single.doseGrams, 4);
  });
}

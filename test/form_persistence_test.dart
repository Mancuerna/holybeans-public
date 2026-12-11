import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/ui/beans/coffee_form_model.dart';
import 'package:holybeans/ui/brews/brew_form_changes.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/core/app_services.dart';

class _FailWriteOnce extends QueryInterceptor {
  String? table;

  void _check(String statement) {
    if (table != null && statement.contains('"$table"')) {
      table = null;
      throw StateError('Injected write failure');
    }
  }

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) {
    for (final statement in statements.statements) {
      _check(statement);
    }
    return executor.runBatched(statements);
  }

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _check(statement);
    return executor.runInsert(statement, args);
  }

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    _check(statement);
    return executor.runUpdate(statement, args);
  }
}

class _FailCleanup extends PhotoStore {
  _FailCleanup() : super(Directory.systemTemp);
  @override
  Future<String> add(Uint8List bytes) async =>
      '11111111-1111-1111-1111-111111111111.jpg';

  @override
  Future<void> delete(String? name) async =>
      throw const FileSystemException('Cleanup failure');
}

Future<void> _settle(BrewFormModel model) async {
  for (var i = 0; i < 500; i++) {
    if (!model.busy) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('Form catalogs did not settle');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late JournalRepository repository;
  late _FailWriteOnce fault;
  setUp(() {
    fault = _FailWriteOnce();
    db = AppDatabase.forTesting(NativeDatabase.memory().interceptWith(fault));
    repository = JournalRepository(db);
  });
  tearDown(() => db.close());
  const photo = '11111111-1111-1111-1111-111111111111.jpg';
  const removed = '22222222-2222-2222-2222-222222222222.jpg';
  final curve = ShotCurve(timesMs: [0, 1000], flow: [0, 1], weight: [0, 1]);

  test(
    'editing coffee and brew photos preserves files used elsewhere',
    () async {
      final directory = await Directory.systemTemp.createTemp('shared-photo-');
      addTearDown(() => directory.delete(recursive: true));
      final store = PhotoStore(directory);
      final shared = await store.add(Uint8List.fromList([1]));
      final unique = await store.add(Uint8List.fromList([2]));
      final coffee = await repository.createCoffee(
        name: 'Coffee',
        roaster: 'R',
      );
      final method = await repository.createMethod(
        name: 'V60',
        category: 'pourover',
      );
      final brew = await repository.createBrew(
        coffeeId: coffee,
        methodId: method,
        methodName: 'V60',
      );
      await repository.setCoffeePhotos(coffee, [shared, unique]);
      await repository.setBrewPhotos(brew, [shared]);
      final coffeeForm = CoffeeFormModel(
        repository: repository,
        existing: await repository.coffee(coffee),
        lots: await repository.coffeeLots(coffee),
        photoStore: store,
        savedPhotos: await repository.coffeePhotos(coffee),
      );
      addTearDown(coffeeForm.dispose);
      coffeeForm.photos.set([]);
      await coffeeForm.save(const []);
      expect(await repository.coffeePhotos(coffee), isEmpty);
      expect(await store.names(), {shared});

      final brewForm = BrewFormModel(
        services: AppServices(
          database: db,
          repository: repository,
          photos: store,
        ),
        existing: await db.select(db.brews).getSingle(),
        coffees: await repository.allCoffees(),
        savedPhotos: await repository.brewPhotos(brew),
      );
      addTearDown(brewForm.dispose);
      await _settle(brewForm);
      await repository.setCoffeePhotos(coffee, [shared]);
      brewForm.setPhotos([]);
      expect(await brewForm.save(), isNotNull);
      expect(await repository.brewPhotos(brew), isEmpty);
      expect(await store.names(), {shared});
    },
  );

  test(
    'switching a saved Brix reading to direct TDS is a reversible edit',
    () async {
      final coffee = await repository.createCoffee(
        name: 'Coffee',
        roaster: 'R',
      );
      final method = await repository.createMethod(
        name: 'Espresso',
        category: 'espresso',
      );
      await repository.createBrew(
        coffeeId: coffee,
        methodId: method,
        methodName: 'Espresso',
        tdsPercent: 6.8,
        brix: 8,
        brixFactor: 0.85,
      );
      final model = BrewFormModel(
        services: AppServices(database: db, repository: repository),
        existing: await db.select(db.brews).getSingle(),
        coffees: await repository.allCoffees(),
      );
      addTearDown(model.dispose);
      await _settle(model);
      final changes = BrewFormChanges(model);
      model.setBrixMode(false);
      expect(changes.changed, isTrue);
      model.setBrixMode(true);
      expect(changes.changed, isFalse);
      model.setBrixMode(false);
      expect(await model.save(), isNotNull);
      final saved = await db.select(db.brews).getSingle();
      expect(saved.tdsPercent, 6.8);
      expect(saved.brix, isNull);
      expect(saved.brixFactor, isNull);
    },
  );

  test('brew photo failure rolls back dose, lot opening, tools and curve; retry saves once', () async {
    final coffee = await repository.createCoffee(
      name: 'Coffee',
      roaster: 'R',
      initialGrams: 100,
    );
    final lot = (await repository.coffeeLots(coffee)).single;
    final method = await repository.createMethod(
      name: 'V60',
      category: 'pourover',
    );
    Future<BrewSaveOutcome> save() => repository.saveBrewWithOutcome(
      BrewInput(
        coffeeId: coffee,
        lotId: lot.id,
        methodId: method,
        methodName: 'V60',
        doseGrams: 15,
      ),
      photos: [photo],
      curve: curve,
    );
    fault.table = 'brew_photos';
    await expectLater(save(), throwsStateError);
    expect(await db.select(db.brews).get(), isEmpty);
    expect(await db.select(db.brewCurves).get(), isEmpty);
    expect(await db.select(db.brewToolSelections).get(), isEmpty);
    expect((await repository.coffeeLots(coffee)).single.remainingGrams, 100);
    expect((await repository.coffeeLots(coffee)).single.openedDate, isNull);
    final outcome = await save();
    expect(await db.select(db.brews).get(), hasLength(1));
    expect((await repository.coffeeLots(coffee)).single.remainingGrams, 85);
    expect(await repository.brewPhotos(outcome.id), [photo]);
    expect(
      (await repository.brewCurve(outcome.id))!.curve.toJson(),
      curve.toJson(),
    );
  });

  test('brew curve failure rolls back a new preparation and stock', () async {
    final coffee = await repository.createCoffee(
      name: 'Coffee',
      roaster: 'R',
      initialGrams: 100,
    );
    final lot = (await repository.coffeeLots(coffee)).single;
    fault.table = 'brew_curves';
    await expectLater(
      repository.saveBrewWithOutcome(
        BrewInput(
          coffeeId: coffee,
          lotId: lot.id,
          methodName: 'V60',
          doseGrams: 15,
        ),
        curve: curve,
      ),
      throwsStateError,
    );
    expect(await db.select(db.brews).get(), isEmpty);
    expect((await repository.coffeeLots(coffee)).single.remainingGrams, 100);
  });

  test(
    'failed brew edit preserves recipe, stock, curve and photo order',
    () async {
      final coffee = await repository.createCoffee(
        name: 'Coffee',
        roaster: 'R',
        initialGrams: 100,
      );
      final lot = (await repository.coffeeLots(coffee)).single;
      final previous = await repository.saveBrewWithOutcome(
        BrewInput(
          coffeeId: coffee,
          lotId: lot.id,
          methodName: 'V60',
          doseGrams: 15,
        ),
        curve: curve,
        photos: [photo, removed],
      );
      final before = await db.select(db.brews).getSingle();
      fault.table = 'brew_photos';
      await expectLater(
        repository.saveBrewWithOutcome(
          BrewInput(
            coffeeId: coffee,
            lotId: lot.id,
            methodName: 'V60',
            doseGrams: 20,
            notes: 'Changed',
          ),
          id: previous.id,
          photos: [removed],
        ),
        throwsStateError,
      );
      expect(await db.select(db.brews).getSingle(), before);
      expect((await repository.coffeeLots(coffee)).single.remainingGrams, 85);
      expect(await repository.brewPhotos(previous.id), [photo, removed]);
    },
  );

  test(
    'cleanup failure is successful and a completed brew form cannot save twice',
    () async {
      final coffee = await repository.createCoffee(
        name: 'Coffee',
        roaster: 'R',
        initialGrams: 100,
      );
      final method = await repository.createMethod(
        name: 'V60',
        category: 'pourover',
      );
      final model = BrewFormModel(
        services: AppServices.forJournal(
          repository,
          parameterSettings: BrewParameterSettings(db),
          photos: _FailCleanup(),
        ),

        coffees: await repository.allCoffees(),
        initialCoffeeId: coffee,
        initialMethodId: method,
      );
      addTearDown(model.dispose);
      await _settle(model);
      model.draft.dose.text = '15';
      model.setPhotos([removed, photo]);
      model.setPhotos([photo]);
      expect(await model.save(), isNotNull);
      expect(await model.save(), isNull);
      expect(await db.select(db.brews).get(), hasLength(1));
      expect((await repository.coffeeLots(coffee)).single.remainingGrams, 85);
    },
  );

  test(
    'a failed cover cleanup preserves the original save error and retry',
    () async {
      final model = CoffeeFormModel(
        repository: repository,
        photoStore: _FailCleanup(),
      );
      addTearDown(model.dispose);
      model.name.text = 'Coffee';
      model.selectedRoastDate = DateTime(2026, 1, 7);
      fault.table = 'coffee_photos';
      await expectLater(
        model.save(const [], cover: Uint8List(1)),
        throwsStateError,
      );
      expect(await repository.allCoffees(), isEmpty);
      expect(model.photos.locked, isFalse);
      await model.save(const []);
      expect((await repository.allLots()).single.roastDate, '2026-01-07');
    },
  );

  test(
    'coffee extras and photos fail atomically; retry creates one coffee',
    () async {
      final model = CoffeeFormModel(repository: repository);
      addTearDown(model.dispose);
      model.name.text = 'Coffee';
      model.shopUrl.text = 'https://example.com/coffee';
      model.isDecaf = true;
      model.initialGrams.text = '100';
      model.photos.set([photo]);
      fault.table = 'coffee_photos';
      await expectLater(model.save(const []), throwsStateError);
      expect(await repository.allCoffees(), isEmpty);
      expect(await repository.allLots(), isEmpty);
      await model.save(const []);
      final coffee = (await repository.allCoffees()).single;
      expect(coffee.isDecaf, isTrue);
      expect(coffee.shopUrl, 'https://example.com/coffee');
      expect(await repository.coffeePhotos(coffee.id), [photo]);
    },
  );

  test(
    'invalid coffee extras leave no new coffee or purchased stock',
    () async {
      await expectLater(
        repository.createCoffeeWithComponents(
          name: 'Coffee',
          roaster: 'R',
          components: const [],
          initialGrams: 100,
          shopUrl: 'javascript:alert(1)',
        ),
        throwsArgumentError,
      );
      expect(await repository.allCoffees(), isEmpty);
      expect(await repository.allLots(), isEmpty);
    },
  );

  test(
    'failed coffee edit restores all fields, origins, lots and extras',
    () async {
      final coffeeId = await repository.createCoffeeWithComponents(
        name: 'Coffee',
        roaster: 'R',
        components: const [],
        initialGrams: 100,
        photos: [photo],
      );
      final previous = await repository.coffee(coffeeId);
      final lot = (await repository.coffeeLots(coffeeId)).single;
      fault.table = 'coffee_photos';
      await expectLater(
        repository.updateCoffeeProfileWithComponents(
          id: coffeeId,
          name: 'Changed',
          roaster: 'New',
          paidPriceCents: 2000,
          components: const [],
          inventoryLotId: lot.id,
          initialGrams: 200,
          remainingGrams: 50,
          updateRemainingStock: true,
          isDecaf: true,
          shopUrl: 'https://example.com',
          photos: [removed],
        ),
        throwsStateError,
      );
      expect(await repository.coffee(coffeeId), previous);
      expect((await repository.coffeeLots(coffeeId)).single, lot);
      expect(await repository.coffeePhotos(coffeeId), [photo]);
    },
  );
}

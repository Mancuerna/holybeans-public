import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/cafe_repository.dart';
import 'package:holybeans/data/repositories/import_attachments.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';

import 'helpers/test_database.dart';

void main() {
  final date = DateTime.utc(2026, 12, 7);
  final metadata = {'backupVersion': '1.0'};
  BeanstatsBackup read(
    Map<String, Object?> data, [
    BqJournal journal = const BqJournal(),
  ]) {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/backup.json')
      ..writeAsStringSync(jsonEncode(data));
    return BeanstatsBackup.read((file, dir, journal, date));
  }

  test(
    'deleting a visit removes its payload and permits a single reimport',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final backup = JournalBackup(db);
      final input = {
        'metadata': metadata,
        'cafeBrews': [
          {
            'uuid': 'drink1',
            'cafeName': 'Shop',
            'coffeeStyle': 'V60',
            'notes': 'UNIQUE-NOTE-123',
            'timestamp': '2026-01-01',
          },
        ],
      };
      Future<BeanstatsBackup> plan() async =>
          read(input, await repo.beanstats.beanconquerorJournal());
      await repo.beanstats.importBeanconqueror((await plan()).plan);
      final old = jsonDecode(await backup.exportJson()) as Map<String, dynamic>;
      (old['data'] as Map<String, dynamic>)['cafeDrinks'] = <Object>[];
      final cafes = CafeRepository(db);
      await cafes.delete((await cafes.read()).drinks.single.id);
      expect(await backup.exportJson(), isNot(contains('UNIQUE-NOTE-123')));
      expect((await plan()).plan.cafeDrinks, hasLength(1));
      await backup.restoreJson(jsonEncode(old));
      expect(await backup.exportJson(), isNot(contains('UNIQUE-NOTE-123')));
      final retry = await plan();
      expect(retry.plan.cafeDrinks, hasLength(1));
      await repo.beanstats.importBeanconqueror(retry.plan);
      expect((await plan()).plan.cafeDrinks, isEmpty);
      expect((await cafes.read()).drinks, hasLength(1));
    },
  );

  test(
    'rejects brew-only exports, invalid collections and duplicate identifiers',
    () {
      for (final json in [
        {'metadata': metadata, 'brews': <Object?>[]},
        {'metadata': metadata, 'beans': <String, Object?>{}},
        {
          'metadata': metadata,
          'beans': [
            {'uuid': 'same'},
            {'uuid': 'same'},
          ],
        },
      ]) {
        expect(() => read(json), throwsFormatException);
      }
    },
  );

  test(
    'rejects truncated records and trailing data before showing a preview',
    () {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final file = File('${dir.path}/backup.json');
      for (final suffix in ['{"uuid":"oops', '{"uuid":"ok"},]}', ']}garbage']) {
        file.writeAsStringSync(
          '{"metadata":{"backupVersion":"1.0"},"beans":[$suffix',
        );
        expect(
          () => BeanstatsBackup.read((file, dir, const BqJournal(), date)),
          throwsFormatException,
        );
      }
    },
  );

  test(
    'writes linked equipment, frozen stock, cafes, media and source changes',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db).beanstats;
      final bean = <String, Object?>{
        'uuid': 'bean',
        'name': 'Natural',
        'createdAt': date.toIso8601String(),
        'initialWeightGrams': 100,
        'imageBase64': 'AQID',
        'rating': 4,
      };
      final data = {
        'metadata': metadata,
        'beans': [bean],
        'homeBrews': [
          {
            'uuid': 'brew',
            'beanUuid': 'bean',
            'timestamp': date.toIso8601String(),
            'equipmentUuids': ['grinder', 'v60', 'scale'],
            'coffeeWeightGrams': 18,
            'brewingStyle': 'Filter',
            'flowData': {
              'weightCurve': [0, 10],
              'pressureCurve': [0, 900],
            },
          },
        ],
        'freezeEntries': [
          for (final id in ['a', 'b'])
            {
              'uuid': id,
              'beanUuid': 'bean',
              'tag': 'same',
              'freezeDate': '2026-12-01',
              'remainingFrozenGrams': 10,
              'originalWeightGrams': 20,
            },
        ],
        'equipment': [
          {'uuid': 'grinder', 'type': 'Grinder', 'name': 'Mill'},
          {'uuid': 'v60', 'type': 'Brewer', 'name': 'V60'},
          {'uuid': 'scale', 'type': 'Scale', 'name': 'Scale'},
        ],
        'roasters': [
          {'uuid': 'roaster', 'name': 'Roaster'},
        ],
        'cafeBrews': [
          {
            'uuid': 'drink',
            'cafeName': 'Shop',
            'coffeeStyle': 'Latte',
            'timestamp': '2026-12-07',
          },
        ],
      };
      final backup = read(data);
      final images = await backup.files(backup.plan.photoNames);
      expect(images.values.single, [1, 2, 3]);
      expect(
        (await backup.readCurve(backup.plan.curveNames.single))!.pressure,
        [0, 9],
      );
      await repo.importBeanconqueror(
        backup.plan,
        photos: {images.keys.single: 'test.jpg'},
        readCurve: backup.readCurve,
      );
      final brew = await db.select(db.brews).getSingle();
      expect(brew.methodName, 'V60');
      expect(brew.grinderName, 'Mill');
      expect((await db.select(db.coffeeLots).getSingle()).remainingGrams, 62);
      expect(await db.select(db.frozenPortions).get(), hasLength(2));
      expect(await db.select(db.brewToolSelections).get(), hasLength(1));
      expect(await db.select(db.cafeDrinks).get(), hasLength(1));
      expect(
        read(data, await repo.beanconquerorJournal()).plan.isEmpty,
        isTrue,
      );
      bean['name'] = 'Washed';
      final changes = read(data, await repo.beanconquerorJournal()).plan;
      expect(changes.changedCoffees, hasLength(1));
      await repo.importBeanconqueror(changes);
      expect((await db.select(db.coffees).getSingle()).name, 'Washed');
      expect((await db.select(db.coffeeLots).getSingle()).remainingGrams, 62);
    },
  );

  test(
    'keeps scale timestamps and flow and rolls back earlier batches',
    () async {
      final backup = read({
        'metadata': metadata,
        'beans': [
          {'uuid': 'bean'},
        ],
        'homeBrews': [
          for (var i = 0; i < 101; i++)
            {
              'uuid': 'brew-$i',
              'beanUuid': 'bean',
              'timestamp': '2026-01-02',
              'weightSamples': [
                {
                  'elapsedSeconds': 0.049,
                  'weightGrams': 5,
                  'flowRateGramsPerSecond': 0,
                },
                {
                  'elapsedSeconds': 0.106,
                  'weightGrams': 6,
                  'flowRateGramsPerSecond': 1.5,
                },
              ],
            },
        ],
      });
      final curve = (await backup.readCurve('brew-0.json'))!;
      expect(curve.timesMs, [49, 106]);
      expect(curve.flow, [0, 1.5]);
      expect(curve.weight, [5, 6]);
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db).beanstats;
      await expectLater(
        repo.importBeanconqueror(
          backup.plan,
          readCurve: (name) async {
            if (name == 'brew-100.json') {
              throw const FormatException('unreadable');
            }
            return backup.readCurve(name);
          },
        ),
        throwsFormatException,
      );
      expect(await db.select(db.brews).get(), isEmpty);
      expect(await db.select(db.importRecords).get(), isEmpty);
      expect(await db.select(db.brewCurves).get(), isEmpty);
      expect(
        (await repo.importBeanconqueror(
          backup.plan,
          readCurve: backup.readCurve,
        )).curves,
        101,
      );
    },
  );

  test(
    'recognizes external BeanConqueror IDs without overwriting the coffee',
    () {
      final backup = read(
        {
          'metadata': metadata,
          'beans': [
            {'uuid': 'new', 'externalId': 'ABC', 'name': 'Other'},
          ],
        },
        const BqJournal(
          beanconquerorOrigins: {
            BqKind.bean: {'abc': ('local', 42)},
          },
        ),
      );
      expect(backup.plan.coffees, isEmpty);
      expect(backup.plan.changedCoffees, isEmpty);
      expect(backup.plan.aliases.single.$2, 'local');
    },
  );
  group('reimporting a Beanstats coffee', () {
    late AppDatabase db;
    late JournalRepository repository;
    late Map<String, Object?> bean;
    late Map<String, Object?> data;
    late List<Map<String, Object?>> brews;
    late List<Map<String, Object?>> portions;
    const cover = '00000000-0000-0000-0000-000000000001.jpg';
    const newCover = '00000000-0000-0000-0000-000000000002.jpg';
    const other = '00000000-0000-0000-0000-000000000003.jpg';

    setUp(() {
      db = memoryDatabase();
      addTearDown(db.close);
      repository = JournalRepository(db);
      bean = {
        'uuid': 'a',
        'name': 'Natural',
        'createdAt': '2026-01-01',
        'initialWeightGrams': 100,
      };
      brews = [];
      portions = [];
      data = {
        'metadata': metadata,
        'beans': [bean],
        'homeBrews': brews,
        'freezeEntries': portions,
      };
    });

    void brew([double grams = 18]) => brews.add({
      'uuid': 'brew-${brews.length}',
      'beanUuid': 'a',
      'coffeeWeightGrams': grams,
      'timestamp': '2026-01-02',
    });
    Future<BqImportPlan> preview() async =>
        read(data, await repository.beanstats.beanconquerorJournal()).plan;
    Future<BqImportSummary> save({
      String? photo,
      Set<BeanstatsChoice> choices = const {},
    }) async {
      final plan = await preview();
      return repository.beanstats.importBeanconqueror(
        plan,
        choices: choices,
        photos: photo == null
            ? const {}
            : {plan.selectedPhotos(choices).single: photo},
      );
    }

    Future<CoffeeLot> lot() => db.select(db.coffeeLots).getSingle();
    Future<Coffee> coffee() => db.select(db.coffees).getSingle();

    for (final firstImport in [true, false]) {
      test(
        'archive preserves leftovers and frozen portions on ${firstImport ? 'import' : 'reimport'}',
        () async {
          brew(72.5);
          portions.add({
            'uuid': 'frozen',
            'beanUuid': 'a',
            'freezeDate': '2026-01-02',
            'remainingFrozenGrams': 20,
            'originalWeightGrams': 20,
          });
          if (!firstImport) await save();
          bean['isArchived'] = true;
          bean['archivedDate'] = '2026-01-03';
          await save();
          final archived = await coffee();
          final bag = await lot();
          expect(archived.archivedAtMs, isNotNull);
          expect(bag.remainingGrams, 7.5);
          expect(bag.archivedAtMs, archived.archivedAtMs);
          expect(await repository.coffeeLots(archived.id), isEmpty);
          expect((await preview()).isEmpty, isTrue);
          final portion = await db.select(db.frozenPortions).getSingle();
          expect(portion.remainingGrams, 20);
          if (firstImport) {
            await repository.setCoffeeArchived(archived.id, archived: false);
          } else {
            bean['isArchived'] = false;
            await save();
          }
          expect((await coffee()).archivedAtMs, isNull);
          expect(
            (await repository.coffeeLots(archived.id)).single.remainingGrams,
            7.5,
          );
          expect((await db.select(db.brews).getSingle()).archivedAtMs, isNull);
          expect(
            (await db.select(db.frozenPortions).getSingle()).id,
            portion.id,
          );
          expect((await preview()).isEmpty, isTrue);
        },
      );
    }

    test('archived stock can be unknown, exhausted or overdrawn', () async {
      bean['isArchived'] = true;
      bean.remove('initialWeightGrams');
      await save();
      expect((await lot()).remainingGrams, isNull);
      bean['initialWeightGrams'] = 100;
      brew(100);
      await save();
      expect((await lot()).remainingGrams, 0);
      expect((await lot()).overdrawGrams, isNull);
      brew(2);
      await save();
      expect((await lot()).overdrawGrams, 2);
      expect((await preview()).isEmpty, isTrue);
    });

    test('correcting the archive date keeps the bag linked and a local stock edit intact', () async {
      await save();
      await db
          .update(db.coffeeLots)
          .write(const CoffeeLotsCompanion(remainingGrams: Value(12)));
      bean['isArchived'] = true;
      bean['archivedDate'] = '2026-01-02';
      await save();
      bean['archivedDate'] = '2026-01-05';
      await save();
      final archived = await coffee();
      expect(
        archived.archivedAtMs,
        DateTime(2026, 1, 5).millisecondsSinceEpoch,
      );
      expect((await lot()).archivedAtMs, archived.archivedAtMs);
      await repository.setCoffeeArchived(archived.id, archived: false);
      expect(
        (await repository.coffeeLots(archived.id)).single.remainingGrams,
        12,
      );
      expect((await preview()).isEmpty, isTrue);
    });

    test('a later purchase stays available when Beanstats retires the original bag', () async {
      brew(94);
      await save();
      final id = (await coffee()).id;
      final original = (await lot()).id;
      await repository.coffees.saveBag(
        id,
        requestId: 'repurchase',
        roastDate: null,
        purchaseDate: null,
        priceCents: null,
        grams: 250,
      );
      bean['isArchived'] = true;
      await save();
      expect((await coffee()).archivedAtMs, isNull);
      expect((await repository.coffeeLot(original))!.remainingGrams, 6);
      expect((await repository.coffeeLots(id)).single.remainingGrams, 250);
      await repository.setCoffeeArchived(id, archived: true);
      await repository.setCoffeeArchived(id, archived: false);
      expect((await repository.coffeeLots(id)).single.id, 'repurchase');
      expect((await preview()).isEmpty, isTrue);
    });

    test('reimport repairs a synchronized archived zero once, without overriding local edits', () async {
      bean['isArchived'] = true;
      brew(92);
      await save();
      final id = (await coffee()).id;
      // Simulate 1.43.2 remembering the forced zero as its import baseline.
      await db
          .update(db.coffeeLots)
          .write(
            const CoffeeLotsCompanion(
              remainingGrams: Value(0),
              archivedAtMs: Value(null),
            ),
          );
      final state =
          (await repository.beanstats.beanconquerorJournal()).beanstats[id]!;
      final payload = await (db.select(
        db.legacyPayloads,
      )..where((p) => p.importRecordId.equals(state.recordId))).getSingle();
      final raw = jsonDecode(payload.rawJson) as Map<String, dynamic>;
      (raw['_holyBeansSync'] as Map<String, dynamic>)['stock'] =
          state.local[BeanstatsField.stock];
      await (db.update(db.legacyPayloads)
            ..where((p) => p.importRecordId.equals(state.recordId)))
          .write(LegacyPayloadsCompanion(rawJson: Value(jsonEncode(raw))));
      expect((await save()).updated, 1);
      expect((await lot()).remainingGrams, 8);
      expect((await lot()).archivedAtMs, (await coffee()).archivedAtMs);
      expect((await preview()).isEmpty, isTrue);
      await db
          .update(db.coffeeLots)
          .write(const CoffeeLotsCompanion(remainingGrams: Value(0)));
      expect((await preview()).isEmpty, isTrue);
      brew(1);
      expect((await preview()).changedCoffees.single.beanstats!.conflicts, {
        BeanstatsField.stock,
      });
      await save();
      expect((await lot()).remainingGrams, 0);
      expect((await preview()).isEmpty, isTrue);
    });

    test('100 g minus two new brews gives 64 g exactly once, including dose corrections', () async {
      await save();
      brew();
      brew();
      final summary = await save();
      expect(summary.brews, 2);
      expect(summary.updated, 1);
      expect((await lot()).remainingGrams, 64);
      expect((await preview()).isEmpty, isTrue);
      await save();
      expect((await lot()).remainingGrams, 64);
      expect(await db.select(db.brews).get(), hasLength(2));
      brews.first['coffeeWeightGrams'] = 85;
      await save();
      expect((await lot()).remainingGrams, 0);
      expect((await lot()).overdrawGrams, 3);
      brews.first['coffeeWeightGrams'] = 20;
      await save();
      expect((await lot()).remainingGrams, 62);
      expect((await lot()).overdrawGrams, isNull);
      data.remove('homeBrews');
      bean['name'] = 'Washed';
      await save();
      expect((await lot()).remainingGrams, 62);
    });

    test(
      'repairs a stale balance from before sync without importing brews again',
      () async {
        brew();
        brew();
        await save();
        final record = await (db.select(
          db.importRecords,
        )..where((r) => r.kind.equals('bean'))).getSingle();
        await (db.update(
          db.legacyPayloads,
        )..where((p) => p.importRecordId.equals(record.id))).write(
          LegacyPayloadsCompanion(
            rawJson: Value(jsonEncode({...bean, 'freezeEntries': <Object?>[]})),
          ),
        );
        await db
            .update(db.coffeeLots)
            .write(const CoffeeLotsCompanion(remainingGrams: Value(100)));
        expect((await save()).brews, 0);
        expect((await lot()).remainingGrams, 64);
        expect((await preview()).isEmpty, isTrue);
      },
    );

    test('replacing a cover removes only unreferenced files', () async {
      final directory = Directory.systemTemp.createTempSync();
      addTearDown(() => directory.deleteSync(recursive: true));
      final store = PhotoStore(directory);
      Future<String> importPhoto(String image) async {
        bean['imageBase64'] = image;
        final backup = read(
          data,
          await repository.beanstats.beanconquerorJournal(),
        );
        final attachments = ImportAttachments(backup.plan, backup, store);
        addTearDown(attachments.close);
        await attachments.save(repository.beanstats, (stage, [done, total]) {});
        return (await repository.photoRecords.coffeePhotos((await coffee()).id))
            .single;
      }

      brew();
      final shared = await importPhoto('AQID');
      await repository.photoRecords.setBrewPhotos(
        (await db.select(db.brews).getSingle()).id,
        [shared],
      );
      final replaced = await importPhoto('BAUG');
      final last = await importPhoto('BwgJ');
      expect(await store.names(), {shared, last});
      expect(store.file(replaced).existsSync(), isFalse);
      bean.remove('imageBase64');
      expect((await preview()).isEmpty, isTrue);
    });

    test(
      'local notes survive automatic balance and cover updates and a restore',
      () async {
        bean['imageBase64'] = 'AQID';
        await save(photo: cover);
        final id = (await coffee()).id;
        await repository.photoRecords.setCoffeePhotos(id, [cover, other]);
        await db
            .update(db.coffees)
            .write(const CoffeesCompanion(notes: Value('local')));
        expect((await preview()).isEmpty, isTrue);
        bean['imageBase64'] = 'BAUG';
        brew();
        await save(photo: newCover);
        expect(await repository.photoRecords.coffeePhotos(id), [
          newCover,
          other,
        ]);
        expect((await lot()).remainingGrams, 82);
        expect((await coffee()).notes, 'local');
        final backup = JournalBackup(db);
        await backup.restoreJson(await backup.exportJson());
        expect((await preview()).isEmpty, isTrue);
        bean['personalNotes'] = 'source';
        expect((await preview()).changedCoffees.single.beanstats!.conflicts, {
          BeanstatsField.details,
        });
        await save();
        expect((await coffee()).notes, 'local');
        expect((await preview()).isEmpty, isTrue);
        bean['personalNotes'] = 'newer';
        await save(choices: {(id, BeanstatsField.details)});
        expect((await coffee()).notes, 'newer');
      },
    );

    test(
      'resolves cover and stock independently and protects later purchases',
      () async {
        bean['imageBase64'] = 'AQID';
        await save(photo: cover);
        final id = (await coffee()).id;
        await repository.photoRecords.setCoffeePhotos(id, [other]);
        await db
            .update(db.coffeeLots)
            .write(const CoffeeLotsCompanion(remainingGrams: Value(50)));
        await db
            .into(db.coffeeLots)
            .insert(
              (await lot()).copyWith(
                id: 'later',
                separatePurchase: const Value(true),
                remainingGrams: const Value(95),
              ),
            );
        expect((await preview()).isEmpty, isTrue);
        bean['imageBase64'] = 'BAUG';
        brew();
        final plan = await preview();
        expect(plan.photoNames, isEmpty);
        expect(plan.changedCoffees.single.beanstats!.conflicts, {
          BeanstatsField.photo,
          BeanstatsField.stock,
        });
        await save(choices: {(id, BeanstatsField.photo)}, photo: newCover);
        expect(await repository.photoRecords.coffeePhotos(id), [newCover]);
        Future<List<double?>> balances() async =>
            (await db.select(db.coffeeLots).get())
                .map((l) => l.remainingGrams)
                .toList();
        expect(await balances(), unorderedEquals([50, 95]));
        expect((await preview()).isEmpty, isTrue);
        brew();
        await save(choices: {(id, BeanstatsField.stock)});
        expect(await balances(), unorderedEquals([64, 95]));
        expect((await preview()).isEmpty, isTrue);
      },
    );

    test(
      'updates frozen portions by UUID and balances both sides together',
      () async {
        Map<String, Object?> frozen(String id) => {
          'uuid': id,
          'beanUuid': 'a',
          'tag': 'BS',
          'freezeDate': '2026-01-01',
          'originalWeightGrams': 20,
          'remainingFrozenGrams': 20,
        };
        portions.add(frozen('one'));
        await save();
        final first = await db.select(db.frozenPortions).getSingle();
        portions.single['remainingFrozenGrams'] = 8;
        portions.insert(0, frozen('two'));
        brew();
        await save();
        expect((await lot()).remainingGrams, 54);
        final updated = await db.select(db.frozenPortions).get();
        expect(updated, hasLength(2));
        expect(updated.singleWhere((p) => p.id == first.id).remainingGrams, 8);
        expect(updated.map((p) => p.label), unorderedEquals(['BS', 'BS-2']));
        expect((await preview()).isEmpty, isTrue);
        portions.clear();
        await save();
        expect((await lot()).remainingGrams, 82);
        expect(
          (await db.select(db.frozenPortions).get()).every(
            (p) => p.remainingGrams == 0,
          ),
          isTrue,
        );
        expect((await preview()).isEmpty, isTrue);
      },
    );

    test('an edit after the preview aborts the whole import', () async {
      await save();
      brew();
      final plan = await preview();
      await db
          .update(db.coffeeLots)
          .write(const CoffeeLotsCompanion(remainingGrams: Value(40)));
      await expectLater(
        repository.beanstats.importBeanconqueror(plan),
        throwsStateError,
      );
      expect((await lot()).remainingGrams, 40);
      expect(await db.select(db.brews).get(), isEmpty);
    });
  });
}

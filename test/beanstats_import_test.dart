import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/cafe_repository.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/data/services/journal_backup.dart';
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
}

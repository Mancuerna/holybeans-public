import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';

import 'helpers/test_database.dart';

void main() {
  final date = DateTime.utc(2026, 12, 7);
  final metadata = {'backupVersion': '1.0'};
  BeanstatsBackup read(
    Map<String, Object?> data, [
    BqJournal journal = const BqJournal(),
  ]) => BeanstatsBackup.read((
    Uint8List.fromList(utf8.encode(jsonEncode(data))),
    journal,
    date,
  ));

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
      expect(backup.images.values.single, [1, 2, 3]);
      expect(backup.recordings.values.single.pressure, [0, 9]);
      await repo.importBeanconqueror(
        backup.plan,
        photos: {backup.images.keys.single: 'test.jpg'},
        curves: backup.recordings,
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

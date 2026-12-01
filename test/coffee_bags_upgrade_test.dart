import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';

import 'helpers/test_database.dart';

void main() {
  final fixture = Platform.environment['HOLYBEANS_BAG_BACKUP'];
  test(
    'restoring an older journal and buying a bag preserves every historical inventory field',
    () async {
      final zip = ZipDecoder().decodeBytes(await File(fixture!).readAsBytes());
      final source = utf8.decode(
        zip.findFile(JournalBackup.archiveJournal)!.content as List<int>,
      );
      final files = {
        for (final f in zip.files)
          if (f.name.startsWith('photos/')) f.name.substring(7),
      };
      final db = memoryDatabase();
      addTearDown(db.close);
      final backup = JournalBackup(db);
      final repo = JournalRepository(db);
      await backup.restoreJson(source, availablePhotos: files);
      final before = (jsonDecode(source) as Map)['data'] as Map;
      final target = (await repo.allCoffees()).first;
      await repo.coffees.saveBag(
        target.id,
        requestId: 'new-test-bag',
        roastDate: null,
        purchaseDate: null,
        grams: 250,
        priceCents: 1600,
        reactivate: true,
      );
      final saved = await backup.exportJson();
      final after = (jsonDecode(saved) as Map)['data'] as Map;
      for (final name in ['lots', 'frozenPortions', 'stockAdjustments']) {
        final rows = {
          for (final row in after[name] as List) row['id']: row as Map,
        };
        for (final old in (before[name] as List?) ?? const []) {
          final row = rows[old['id']];
          expect(row != null, isTrue);
          expect(
            (old as Map).entries.every(
              (field) => row![field.key] == field.value,
            ),
            isTrue,
            reason: 'Historical $name field changed',
          );
        }
      }
      await backup.restoreJson(saved, availablePhotos: files);
      expect(
        jsonEncode((jsonDecode(await backup.exportJson()) as Map)['data']) ==
            jsonEncode(after),
        isTrue,
      );
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    },
    skip: fixture == null
        ? 'Set HOLYBEANS_BAG_BACKUP to a private backup ZIP.'
        : false,
  );
}

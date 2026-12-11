import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/cafe_repository.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/data/services/journal_restore.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/cafe_journal.dart';

import 'helpers/test_database.dart';

void main() {
  test(
    'deleting coffees and brews keeps files referenced by cafe drinks',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final home = JournalRepository(db);
      const photo = '11111111-1111-1111-1111-111111111111.jpg';
      await CafeRepository(db).save(
        CafeDrinkInput(
          cafe: const CafeInput(name: 'Cafe'),
          drinkType: 'V60',
          drankAt: DateTime(2026),
          photos: [photo],
        ),
      );
      final coffee = await home.createCoffee(name: 'Coffee', roaster: 'R');
      final brew = await home.createBrew(coffeeId: coffee, methodName: 'V60');
      await home.setBrewPhotos(brew, [photo]);
      expect(await home.deleteBrew(brew), isEmpty);
      await home.setCoffeePhotos(coffee, [photo]);
      expect(await home.deleteUnusedCoffee(coffee), isEmpty);
    },
  );

  test('cafe-only photo is exported and restored with the journal', () async {
    final dir = await Directory.systemTemp.createTemp('cafe-photo-backup-');
    final db = memoryDatabase();
    final store = PhotoStore(Directory('${dir.path}/photos'));
    try {
      final bytes = Uint8List.fromList([255, 216, 255, 1, 2, 3, 255, 217]);
      final name = await store.add(bytes);
      await CafeRepository(db).save(
        CafeDrinkInput(
          cafe: const CafeInput(name: 'Cafe'),
          drinkType: 'V60',
          drankAt: DateTime(2026),
          photos: [name],
        ),
      );
      final backup = JournalBackup(db);
      final archive = await backup.exportArchive(store);
      expect(JournalBackup.readArchive(archive).$2[name], bytes);
      await store.delete(name);
      await backup.restoreArchive(archive, store);
      expect(await store.file(name).readAsBytes(), bytes);
      expect((await CafeRepository(db).read()).photos.single.fileName, name);
      expect(JournalBackup.inspectArchive(archive).cafeDrinks, 1);
      final home = JournalRepository(db);
      final coffee = await home.createCoffee(
        name: 'Existing bag',
        roaster: 'Roaster',
      );
      await home.setCoffeePhotos(coffee, [name]);
      final cafes = CafeRepository(db);
      final unused = await cafes.delete((await cafes.read()).drinks.single.id);
      expect(unused, isEmpty);
      expect(await store.file(name).readAsBytes(), bytes);
      await store.deleteBestEffort(await home.deleteUnusedCoffee(coffee));
      expect(store.file(name).existsSync(), isFalse);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });
}

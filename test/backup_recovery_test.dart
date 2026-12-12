import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/backup_state.dart';
import 'package:holybeans/data/repositories/cafe_repository.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/auto_backups.dart';
import 'package:holybeans/data/services/backup_coordinator.dart';
import 'package:holybeans/data/services/backup_folder.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/data/services/journal_restore.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/auto_backup.dart';
import 'package:holybeans/domain/cafe_journal.dart';
import 'package:holybeans/domain/cupping.dart';

import 'helpers/test_database.dart';

class _HeldFolder implements BackupFolder {
  final started = Completer<void>();
  final finish = Completer<void>();
  @override
  Future<void> save(String uri, Uint8List bytes, DateTime day) async {
    started.complete();
    await finish.future;
  }

  @override
  Future<bool> isAvailable(String uri) async => true;
  @override
  Future<void> release(String uri) async {}
  @override
  Future<PickedFolder?> pick() async =>
      const PickedFolder(uri: 'folder', name: 'Test');
}

class _HeldPhoto extends Fake implements File {
  final reading = Completer<void>();
  final finish = Completer<void>();
  @override
  bool existsSync() => true;
  @override
  Future<Uint8List> readAsBytes() async {
    reading.complete();
    await finish.future;
    return Uint8List.fromList([1, 2, 3]);
  }
}

class _HeldPhotos extends PhotoStore {
  _HeldPhotos(super.directory);
  final photo = _HeldPhoto();
  @override
  File file(String name) => photo;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late AppDatabase db;
  late JournalRepository repo;
  late JournalBackup backup;
  late BackupCoordinator coordinator;
  late DateTime now;
  late AutoBackups copies;
  late _HeldFolder folder;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('hb-audit-');
    now = DateTime.utc(2026, 1, 1, 12);
    db = memoryDatabase();
    repo = JournalRepository(db);
    backup = JournalBackup(db);
    copies = AutoBackups(Directory('${dir.path}/copies'));
    folder = _HeldFolder();
    coordinator = BackupCoordinator(
      database: db,
      photos: null,
      onChanged: () {},
      clock: () => now,
      services: BackupServices(
        autoBackups: copies,
        folder: folder,
        state: BackupStateStore(File('${dir.path}/state.json')),
      ),
    )..start();
  });
  tearDown(() async {
    coordinator.dispose();
    await db.close();
    await dir.delete(recursive: true);
  });

  test('an empty install creates no copy, a catalog change does', () async {
    expect(await coordinator.beforeRestore(), SafetyCopyResult.empty);
    expect(await copies.list(), isEmpty);
    await repo.createMethod(name: 'V60', category: 'pourover');
    expect(await coordinator.beforeRestore(), SafetyCopyResult.saved);
    expect(await coordinator.beforeRestore(), SafetyCopyResult.equivalent);
    final entry = (await copies.list()).single;
    await copies.file(entry).writeAsBytes([1, 2]);
    expect(await coordinator.beforeRestore(), SafetyCopyResult.failed);
  });

  test('an unfinished cupping alone warrants a safety copy', () async {
    await repo.createCuppingSession(CuppingDraft()..name = 'Morning');
    expect(await coordinator.beforeRestore(), SafetyCopyResult.saved);
    final bytes = await copies.read((await copies.list()).single);
    expect(JournalBackup.inspectArchive(bytes).cuppingSessions, 1);
  });

  test('a cafe-only journal is recoverable after a restore', () async {
    final original = await repo.createCoffee(
      name: 'Other journal',
      roaster: 'R',
    );
    final replacement = await backup.exportJson();
    await repo.deleteUnusedCoffee(original);
    await CafeRepository(db).save(
      CafeDrinkInput(
        cafe: const CafeInput(name: 'Cafe', city: 'Madrid', country: 'España'),
        drinkType: 'V60',
        drankAt: now,
        priceCents: 400,
      ),
    );
    final before = await backup.exportJson();
    expect(JournalBackup.inspectJson(before).cafeDrinks, 1);
    expect(journalDigest(before).empty, isFalse);
    expect(await coordinator.beforeRestore(), SafetyCopyResult.saved);
    await backup.restoreWithPhotos(
      replacement,
      const {},
      PhotoStore(Directory('${dir.path}/photos')),
    );
    expect(JournalBackup.inspectJson(await backup.exportJson()).cafeDrinks, 0);
    expect((await repo.allCoffees()).single.name, 'Other journal');
    final (undo, _) = JournalBackup.readArchive(
      await copies.read((await copies.list()).single),
    );
    await backup.restoreJson(undo);
    expect((await CafeRepository(db).read()).drinks.single.drinkType, 'V60');
    expect(await repo.allCoffees(), isEmpty);
  });

  test(
    'a deferred change is saved once after 24 hours without another write',
    () async {
      await repo.createCoffee(name: 'first', roaster: 'R');
      await coordinator.check();
      expect(await copies.list(), hasLength(1));
      now = now.add(const Duration(hours: 1));
      await repo.createCoffee(name: 'second', roaster: 'R');
      await pumpEventQueue();
      await coordinator.check();
      final digest = journalDigest(await backup.exportJson());
      expect(coordinator.state.journalFingerprint, digest.fingerprint);
      now = now.add(const Duration(days: 2));
      await coordinator.check();
      await coordinator.check();
      final entries = await copies.list();
      expect(entries, hasLength(2));
      expect(
        autoBackupNeeded(
          entries: entries,
          fingerprint: digest.fingerprint,
          journalEmpty: false,
          now: now,
        ),
        isFalse,
      );
      expect(
        JournalBackup.inspectArchive(await copies.read(entries.first)).coffees,
        2,
      );
    },
  );

  test(
    'a delayed folder write preserves the newer journal fingerprint',
    () async {
      await repo.createCoffee(name: 'first', roaster: 'R');
      await coordinator.check();
      final writing = coordinator.chooseFolder();
      await folder.started.future;
      await repo.createCoffee(name: 'second', roaster: 'R');
      await pumpEventQueue();
      await coordinator.check();
      final latest = journalDigest(await backup.exportJson()).fingerprint;
      expect(coordinator.state.journalFingerprint, latest);
      folder.finish.complete();
      await writing;
      expect(coordinator.state.journalFingerprint, latest);
      expect(
        coordinator.state.journalFingerprint,
        isNot(coordinator.state.folderFingerprint),
      );
      now = now.add(const Duration(days: 2));
      expect(coordinator.folderReminderDue, isTrue);
    },
  );

  test('a folder write completed first leaves the next change due', () async {
    await repo.createCoffee(name: 'first', roaster: 'R');
    folder.finish.complete();
    await coordinator.chooseFolder();
    expect(
      coordinator.state.folderFingerprint,
      coordinator.state.journalFingerprint,
    );
    await repo.createCoffee(name: 'second', roaster: 'R');
    await pumpEventQueue();
    await coordinator.check();
    now = now.add(const Duration(days: 2));
    expect(coordinator.folderReminderDue, isTrue);
  });

  test('rotation keeps the new undo copy after a clock rollback', () async {
    for (var i = 0; i < autoBackupsKept; i++) {
      await repo.createCoffee(name: 'future $i', roaster: 'R');
      now = now.add(const Duration(days: 1));
      await coordinator.beforeRestore();
    }
    expect(await copies.list(), hasLength(autoBackupsKept));
    now = now.subtract(const Duration(days: 20));
    await repo.createCoffee(name: 'must keep', roaster: 'R');
    final latest = journalDigest(await backup.exportJson()).fingerprint;
    expect(await coordinator.beforeRestore(), SafetyCopyResult.saved);
    final entries = await copies.list();
    expect(entries, hasLength(autoBackupsKept));
    now = now.add(const Duration(hours: 1));
    expect(await coordinator.beforeRestore(), SafetyCopyResult.equivalent);
    final kept = entries.singleWhere((e) => e.fingerprint == latest);
    expect(
      JournalBackup.inspectArchive(await copies.read(kept)).coffees,
      autoBackupsKept + 1,
    );
  });

  for (final folderCopy in [false, true]) {
    test(
      'photo capture releases SQLite and preserves the snapshot (folder $folderCopy)',
      () async {
        final coffee = await repo.createCoffee(name: 'Export', roaster: 'R');
        const name = '00000000-0000-4000-8000-000000000001.jpg';
        await repo.setCoffeePhotos(coffee, [name]);
        final photos = _HeldPhotos(dir);
        Future<Uint8List> exportFolder() async {
          final (snapshot, files) = await JournalSnapshot.takeWithPhotos(
            backup,
            photos,
          );
          return JournalBackup.encodeArchive(snapshot.source, files);
        }

        final exporting = folderCopy
            ? exportFolder()
            : backup.exportArchive(photos);
        await photos.photo.reading.future;
        try {
          await repo
              .createMethod(name: 'V60', category: 'pourover')
              .timeout(const Duration(seconds: 5));
          await repo.setCoffeePhotos(coffee, []);
        } finally {
          photos.photo.finish.complete();
        }
        final (source, files) = JournalBackup.readArchive(await exporting);
        expect(files.keys, [name]);
        await backup.restoreJson(source, availablePhotos: files.keys.toSet());
        expect(await repo.coffeePhotos(coffee), [name]);
        expect(await repo.allMethods(), isEmpty);
      },
    );
  }
}

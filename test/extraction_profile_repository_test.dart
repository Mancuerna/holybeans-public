import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/extraction_profile.dart';

import 'helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'V2 catalog keeps legacy IDs, bilingual instructions and target yields',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db).extractionProfiles;
      final profiles = await repo.watchLibrary().first;
      expect(
        {for (final entry in profiles) entry.profile.name: entry.profile.id},
        {
          'Big Sur': 'holybeans-base/big-sur-lance-v1',
          'Blooming Yeet': 'holybeans-base/yeet-v1',
          'Classic 9 Bar': 'holybeans-base/classic-9-bar',
          'ExDos': 'holybeans-base/exdos-v1',
          'Linea Mini at Home': 'holybeans-base/linea-mini-at-home',
          'Modern 6 Bar': 'holybeans-base/modern-6-bar',
          'Slayer at Home': 'holybeans-base/slayer-at-home-v1',
          'Soup': 'holybeans-base/soup-v1',
        },
      );
      for (final entry in profiles) {
        final profile = entry.profile;
        expect(entry.base, isTrue);
        expect(
          profile.predictedGrams,
          closeTo(profile.targetGrams!, .005),
          reason: profile.name,
        );
        expect(profile.notes, isNotEmpty);
        expect(profile.notesEn, isNotEmpty);
        final copy = ExtractionProfile.decode(
          profile.copyWith(id: 'copy').encode(),
        );
        expect(copy.notesFor('es'), profile.notes);
        expect(copy.notesFor('en'), profile.notesEn);
        expect(copy.notesEn, isNot(copy.notes));
        if (profile.name == 'Blooming Yeet') {
          for (final name in ['bianca', 'janesh', 'chhabra', 'terebat']) {
            expect(
              '${profile.notes} ${profile.notesEn}'.toLowerCase(),
              isNot(contains(name)),
            );
          }
        }
      }
    },
  );

  test(
    'base library is protected, searchable metadata survives an editable copy',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db).extractionProfiles;
      final initial = await repo.watchLibrary().first;
      expect(initial, hasLength(8));
      final base = initial
          .singleWhere((entry) => entry.profile.name == 'ExDos')
          .profile;
      await expectLater(
        repo.save(base.copyWith(name: 'Changed')),
        throwsStateError,
      );
      await expectLater(repo.delete(base.id), throwsStateError);
      await repo.favorite(base.id, true);
      final copy = base.copyWith(
        id: 'copy',
        name: 'aardvark',
        roast: 'Medium Roast',
      );
      await repo.save(copy);
      final entries = await repo.watchLibrary().first;
      expect(entries.first.base, isFalse);
      expect(entries.first.profile.roast, 'Medium Roast');
      expect(entries.first.profile.style, base.style);
      expect(entries.first.profile.drink, base.drink);
      final original = entries.singleWhere((e) => e.profile.id == base.id);
      expect(original.favorite, isTrue);
      expect(original.profile.roast, 'Light Roast');
      expect(entries, hasLength(9));
    },
  );

  test(
    'library and immutable brew snapshot survive edits, deletion and backup',
    () async {
      final db = memoryDatabase();
      final restored = memoryDatabase();
      addTearDown(db.close);
      addTearDown(restored.close);
      final repo = JournalRepository(db);
      final library = repo.extractionProfiles;
      final p = ExtractionProfile.example('profile', 'Original');
      await library.save(p);
      await library.favorite(p.id, true);
      await library.used(p.id);
      await library.save(p.copyWith(notes: 'Updated'));
      final row = (await library.watch().first).single;
      expect(row.isFavorite, isTrue);
      expect(row.lastUsedAtMs, isNotNull);
      final coffee = await repo.createCoffee(
        name: 'Coffee',
        roaster: 'Test',
        initialGrams: 250,
      );
      await repo.saveBrewWithOutcome(
        BrewInput(
          coffeeId: coffee,
          methodName: 'Espresso',
          extractionProfileJson: p.encode(),
          doseGrams: 18,
        ),
      );
      final brew = (await db.select(db.brews).get()).single;
      await library.save(p.copyWith(name: 'Changed'));
      expect(
        (await db.select(db.brews).getSingle()).extractionProfileJson,
        p.encode(),
      );
      final source = await JournalBackup(db).exportJson();
      await JournalBackup(restored).restoreJson(source);
      expect(
        (await restored.select(restored.extractionProfiles).getSingle())
            .isFavorite,
        isTrue,
      );
      expect(
        (await restored.select(restored.brews).getSingle())
            .extractionProfileJson,
        p.encode(),
      );
      await library.delete(p.id);
      expect(await library.watch().first, isEmpty);
      expect((await db.select(db.brews).getSingle()).id, brew.id);
      expect(
        (await db.select(db.brews).getSingle()).extractionProfileJson,
        p.encode(),
      );
      await repo.saveBrewWithOutcome(
        BrewInput(coffeeId: coffee, methodName: 'Espresso', doseGrams: 18),
        id: brew.id,
      );
      expect(
        (await db.select(db.brews).getSingle()).extractionProfileJson,
        p.encode(),
      );
      await repo.saveBrewWithOutcome(
        BrewInput(
          coffeeId: coffee,
          methodName: 'Espresso',
          doseGrams: 18,
          replaceExtractionProfile: true,
        ),
        id: brew.id,
      );
      expect(
        (await db.select(db.brews).getSingle()).extractionProfileJson,
        isNull,
      );
    },
  );
  test(
    'invalid restored profile rolls back and old backups have an empty library',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      await repo.extractionProfiles.save(
        ExtractionProfile.example('p', 'Keep'),
      );
      final backup = JournalBackup(db);
      final source = await backup.exportJson();
      final bad = jsonDecode(source) as Map<String, dynamic>;
      (bad['data']['extractionProfiles'] as List).first['dataJson'] = '{}';
      await expectLater(
        backup.restoreJson(jsonEncode(bad)),
        throwsFormatException,
      );
      expect((await repo.extractionProfiles.watch().first).single.id, 'p');
      final legacy = jsonDecode(source) as Map<String, dynamic>;
      legacy['version'] = 36;
      (legacy['data'] as Map).remove('extractionProfiles');
      await backup.restoreJson(jsonEncode(legacy));
      expect(await repo.extractionProfiles.watch().first, isEmpty);
    },
  );
}

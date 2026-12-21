import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/ui/settings/beanconqueror_import_page.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  testWidgets('preview lets the user resolve a bag conflict independently', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repository = JournalRepository(db);
    final importer = repository.beanstats;
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    Future<BeanstatsBackup> read(int count) async {
      final file = File('${dir.path}/backup.json')
        ..writeAsStringSync(
          jsonEncode({
            'metadata': {'backupVersion': '1.0'},
            'beans': [
              {
                'uuid': 'a',
                'name': 'Sidamo',
                'initialWeightGrams': 100,
                'createdAt': '2026-01-01',
              },
            ],
            'homeBrews': [
              for (var i = 0; i < count; i++)
                {
                  'uuid': 'b$i',
                  'beanUuid': 'a',
                  'coffeeWeightGrams': 18,
                  'timestamp': '2026-01-02',
                },
            ],
          }),
        );
      return BeanstatsBackup.read((
        file,
        dir,
        await importer.beanconquerorJournal(),
        DateTime.utc(2026),
      ));
    }

    final preview = await tester.runAsync(() async {
      await importer.importBeanconqueror((await read(0)).plan);
      await db
          .update(db.coffeeLots)
          .write(const CoffeeLotsCompanion(remainingGrams: Value(77)));
      return read(2);
    });
    BqImportSummary? result;
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('es'),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => BeanconquerorImportPage(
                  plan: preview!.plan,
                  repository: repository,
                  beanstats: true,
                  extra: preview,
                ),
              ),
            ),
            child: const Text('Abrir'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Abrir'));
    await tester.pumpAndSettle();
    final option = find.byType(CheckboxListTile);
    await tester.ensureVisible(option);
    expect(find.textContaining('77 g → 64 g'), findsOneWidget);
    expect(tester.widget<CheckboxListTile>(option).value, isFalse);
    await tester.tap(option);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(option).value, isTrue);
    final button = find.byKey(const ValueKey('bq-import'));
    await tester.ensureVisible(button);
    await tester.runAsync(() async {
      await tester.tap(button);
      for (var i = 0; i < 100 && result == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      expect(result?.brews, 2);
      expect((await db.select(db.coffeeLots).getSingle()).remainingGrams, 64);
      expect((await read(2)).plan.isEmpty, isTrue);
    });
    await tester.pumpAndSettle();
  });
}

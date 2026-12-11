import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/import_attachments.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/import_workspace.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';

import 'helpers/beanconqueror_fixture.dart';
import 'helpers/test_database.dart';

void main() {
  test('cancelling before preview removes a partial copy', () async {
    late Directory dir;
    final result = await ImportWorkspace.run<bool?>((workspace) async {
      await workspace.copy((target) async {
        dir = target.parent;
        await target.writeAsString('partial');
      });
      return null;
    });
    expect(result, isNull);
    expect(dir.existsSync(), isFalse);
  });

  test(
    'a broken Beanstats document releases its temporary directory',
    () async {
      late Directory dir;
      await expectLater(
        ImportWorkspace.run(
          (workspace) => workspace.beanstats((target) async {
            dir = target.parent;
            await target.writeAsString('{');
          }, const BqJournal()),
        ),
        throwsFormatException,
      );
      expect(dir.existsSync(), isFalse);
    },
  );

  test('a retry keeps ZIP attachments until the preview closes', () async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    late Directory dir;
    final summary = await ImportWorkspace.run((workspace) async {
      final preview = await workspace.document((target) async {
        dir = target.parent;
        await target.writeAsBytes(folderZip());
      }, const BqJournal());
      final files = ImportAttachments(preview.plan, preview.extra, null);
      addTearDown(files.close);
      await expectLater(
        files.save(repo.beanconqueror, (stage, [done, total]) {
          if (stage == ImportStage.saving) throw const FileSystemException();
        }),
        throwsA(isA<FileSystemException>()),
      );
      expect(await repo.allCoffees(), isEmpty);
      expect(dir.existsSync(), isTrue);
      return files.save(repo.beanconqueror, (stage, [done, total]) {});
    });
    expect(summary.curves, 1);
    expect(summary.coffees, 2);
    expect(summary.brews, 2);
    expect(dir.existsSync(), isFalse);
  });
}

import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';

import 'helpers/test_database.dart';

void main() {
  test(
    'imports a full backup over 200 MiB and recognizes it on retry',
    () async {
      final directory = await Directory.systemTemp.createTemp();
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/source');
      final out = file.openSync(mode: FileMode.write);
      const count = 201;
      final photo = 'AQID' * (256 * 1024);
      final flow = {
        'weightCurve': [0, 10],
        'pressureCurve': [0, 900],
      };
      try {
        out.writeStringSync('{"homeBrews":[');
        for (var i = 0; i < count; i++) {
          if (i > 0) out.writeStringSync(',');
          out.writeStringSync(
            jsonEncode({
              'uuid': 'brew-$i',
              'beanUuid': 'bean',
              'timestamp': '2026-01-01',
              'notes': 'Café "flecha →" } ]',
              'imageBase64': photo,
              'flowData': flow,
            }),
          );
        }
        out.writeStringSync(
          '],"beans":[{"uuid":"bean"}],"metadata":{"backupVersion":"1.0"}}',
        );
      } finally {
        out.closeSync();
      }
      expect(file.lengthSync(), greaterThan(200 * 1024 * 1024));
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db).beanstats;
      Future<BeanstatsBackup> preview(BqJournal journal) async {
        final stage = await directory.createTemp();
        return compute(BeanstatsBackup.read, (
          file,
          stage,
          journal,
          DateTime.utc(2026),
        ));
      }

      final backup = await preview(const BqJournal());
      final names = backup.plan.photoNames;
      expect(names, hasLength(count));
      final bytes = (await backup.files({names.last})).values.single;
      expect(bytes.length, 768 * 1024);
      expect(bytes.take(3), [1, 2, 3]);
      final summary = await repo.importBeanconqueror(
        backup.plan,
        photos: {for (final name in names) name: name},
        readCurve: backup.readCurve,
      );
      expect(summary.brews, count);
      expect(summary.photos, count);
      expect(summary.curves, count);
      expect(
        (await preview(await repo.beanconquerorJournal())).plan.isEmpty,
        isTrue,
      );
    },
    tags: 'slow',
    timeout: const Timeout(Duration(minutes: 4)),
  );
}

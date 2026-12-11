import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/services/beanconqueror_archive.dart';
import 'package:holybeans/data/services/beanconqueror_sources.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/data/services/export_folder.dart';
import 'package:holybeans/data/services/import_document.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';

typedef ImportPreview = ({BqImportPlan plan, BqExtraFiles extra});

/// Owns the files for a single preview, including retries of the same import.
class ImportWorkspace {
  Directory? _directory;
  int _next = 0;

  static Future<T> run<T>(Future<T> Function(ImportWorkspace) action) async {
    final workspace = ImportWorkspace();
    try {
      return await action(workspace);
    } finally {
      await workspace.close();
    }
  }

  Future<File> copy(CopyDocument write) async {
    final directory = _directory ??= Directory.systemTemp.createTempSync(
      'journal-import-',
    );
    final file = File('${directory.path}/document-${_next++}');
    await write(file);
    return file;
  }

  Future<BeanstatsBackup> beanstats(
    CopyDocument write,
    BqJournal journal,
  ) async {
    final file = await copy(write);
    final backup = await compute(BeanstatsBackup.read, (
      file,
      file.parent,
      journal,
      DateTime.now(),
    ));
    await file.delete();
    return backup;
  }

  Future<ImportPreview> document(CopyDocument write, BqJournal journal) async {
    final file = await copy(write);
    final (data, names) = await compute(
      BeanconquerorArchive.readDocument,
      file,
    );
    return (
      plan: planBeanconquerorImport(data, journal, now: DateTime.now()),
      extra: ZipExtraFiles(file, names),
    );
  }

  Future<ImportPreview?> folder(
    ExportFolder folder,
    String uri,
    BqJournal journal,
  ) async {
    final files = await folder.list(uri);
    final data = await FolderExtraFiles.exportOf(folder, files, copyZip: copy);
    if (data == null) return null;
    return (
      plan: planBeanconquerorImport(data, journal, now: DateTime.now()),
      extra: FolderExtraFiles(folder, files),
    );
  }

  Future<void> close() async {
    try {
      await _directory?.delete(recursive: true);
    } on FileSystemException catch (error, stack) {
      reportError(error, stack);
    }
    _directory = null;
  }
}

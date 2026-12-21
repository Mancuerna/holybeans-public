import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/repositories/beanconqueror_repository.dart';
import 'package:holybeans/data/repositories/photos_repository.dart';
import 'package:holybeans/data/services/beanconqueror_archive.dart';
import 'package:holybeans/data/services/beanconqueror_sources.dart';
import 'package:holybeans/data/services/beanstats_backup.dart';
import 'package:holybeans/data/services/import_workspace.dart';
import 'package:holybeans/data/services/photo_resizer.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';
import 'package:holybeans/domain/beanconqueror/bq_values.dart';
import 'package:holybeans/domain/shot_curve.dart';

enum ImportStage { photos, curves, saving }

/// Resolves loose files before archives. Keep the sources available for retries.
class ImportAttachments {
  ImportAttachments(this.plan, this.extra, this.photos);

  final BqImportPlan plan;
  final choices = <BeanstatsChoice>{};
  Set<String> get photoNames => plan.selectedPhotos(choices);
  final BqExtraFiles? extra;
  final PhotoStore? photos;
  final _workspace = ImportWorkspace();
  Future<void> close() => _workspace.close();

  /// Picked files by the BeanConqueror file name they stand for.
  final _picked = <String, XFile>{};

  /// Where curves and photos come from: the export's own and any ZIP
  /// picked.
  late final _bundles = <BqExtraFiles>[?extra];

  bool available(String name) =>
      _picked.containsKey(name) ||
      _bundles.any((bundle) => bundle.names.contains(name));

  Future<void> add(List<XFile> files) async {
    final wanted = {if (photos != null) ...photoNames, ...plan.curveNames};
    for (final file in files) {
      final name = bqFileName(file.name.isEmpty ? file.path : file.name);
      if (wanted.contains(name)) _picked[name] = file;
      if (!name.toLowerCase().endsWith('.zip')) continue;
      try {
        final copy = await _workspace.copy(
          (target) => file.saveTo(target.path),
        );
        final zip = await ZipExtraFiles.of(copy);
        if (zip != null && zip.names.any(wanted.contains)) _bundles.add(zip);
      } on Object catch (error, stack) {
        reportError(error, stack);
      }
    }
  }

  Future<BqImportSummary> save(
    BeanconquerorRepository importer,
    void Function(ImportStage, [int?, int?]) show,
  ) async {
    final stored = <String, String>{};
    try {
      if (photos case final store?) {
        await _storePhotos(
          store,
          stored,
          (done, total) => show(ImportStage.photos, done, total),
        );
      }
      final curves = <String, ShotCurve>{};
      final loose = plan.curveNames.where(_picked.containsKey).toList();
      if (loose.isNotEmpty) show(ImportStage.curves);
      for (var start = 0; start < loose.length; start += 25) {
        curves.addAll(
          await compute(BeanconquerorArchive.curvesFromFiles, [
            for (final name in loose.skip(start).take(25))
              (name, await _picked[name]!.readAsBytes()),
          ]),
        );
      }
      for (final bundle in _bundles) {
        if (bundle is BeanstatsBackup) continue;
        final wanted = _fromBundle(bundle, plan.curveNames, curves.keys);
        if (wanted.isEmpty) continue;
        show(ImportStage.curves);
        curves.addAll(
          await bundle.curves(
            wanted,
            onProgress: (done, total) => show(ImportStage.curves, done, total),
          ),
        );
      }
      show(ImportStage.saving);

      final backup = extra;
      final result = await importer.importBeanconqueror(
        plan,
        choices: choices,
        photos: stored,
        curves: curves,
        readCurve: backup is BeanstatsBackup ? backup.readCurve : null,
      );
      // Shared files must survive replacement. Cleanup after commit cannot
      // roll back a successful import or discard the new photos.
      try {
        final replaced = [
          for (final change in plan.changedCoffees)
            if (change.beanstats
                    ?.selected(change.localId, choices)
                    .contains(BeanstatsField.photo) ==
                true)
              ?change.beanstats?.before.cover,
        ];
        if (replaced.isNotEmpty && photos != null) {
          final unused = await PhotoRepository(importer.database)
              .unreferencedPhotos(replaced);
          await photos!.deleteBestEffort(unused);
        }
      } catch (error, stack) {
        reportError(error, stack);
      }
      return result;
    } on Object {
      await photos?.deleteBestEffort(stored.values);
      rethrow;
    }
  }

  /// Photos read per trip to a folder or ZIP, so only a few full-size ones
  /// are in memory at once.
  static const _photoBatch = 12;

  /// Shrinks and stores the photos the import refers to, from the files
  /// picked and then from each folder or ZIP, noting where each went in
  /// [stored].
  Future<void> _storePhotos(
    PhotoStore store,
    Map<String, String> stored,
    BqProgress reportProgress,
  ) async {
    final total = photoNames.where(available).length;
    if (total == 0) return;
    var done = 0;
    void report() => reportProgress(done, total);

    Future<void> keep(Iterable<MapEntry<String, Uint8List>> photos) =>
        shrinkEach(photos, (name, bytes) async {
          stored[name] = await store.add(bytes);
          done++;
          report();
        });

    report();
    final loose = [
      for (final MapEntry(key: name, value: file) in _picked.entries)
        if (photoNames.contains(name)) (name, file),
    ];
    for (var start = 0; start < loose.length; start += _photoBatch) {
      await keep([
        for (final (name, file) in loose.skip(start).take(_photoBatch))
          MapEntry(name, await file.readAsBytes()),
      ]);
    }
    for (final bundle in _bundles) {
      final wanted = _fromBundle(bundle, photoNames, stored.keys).toList()
        ..sort();
      final batchSize = bundle is BeanstatsBackup ? 1 : _photoBatch;
      for (var start = 0; start < wanted.length; start += batchSize) {
        final files = await bundle.files(
          wanted.skip(start).take(batchSize).toSet(),
        );
        await keep(files.entries);
      }
    }
  }

  /// Which of [names] to take from [bundle]: those it has and that were
  /// not taken already.
  static Set<String> _fromBundle(
    BqExtraFiles bundle,
    Set<String> names,
    Iterable<String> taken,
  ) => names.where(bundle.names.contains).toSet().difference(taken.toSet());
}

import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/repositories/import_attachments.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/beanconqueror_archive.dart';
import 'package:holybeans/data/services/beanconqueror_sources.dart';
import 'package:holybeans/data/services/export_folder.dart';
import 'package:holybeans/data/services/import_document.dart';
import 'package:holybeans/data/services/import_workspace.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/detail_widgets.dart' show formatGrams;
import 'package:holybeans/ui/core/form_widgets.dart';

/// What an import brought, in one line.
String bqSummaryMessage(AppLocalizations s, BqImportSummary summary) {
  final added = summary.coffees + summary.brews > 0
      ? s.bqImported(summary.coffees, summary.brews)
      : null;
  final photos = summary.photos > 0 ? s.bqPhotosAdded(summary.photos) : null;
  final curves = summary.curves > 0 ? s.bqCurvesAdded(summary.curves) : null;
  final updated = summary.updated > 0
      ? s.bqUpdatedCount(summary.updated)
      : null;
  final parts = [
    ?added,
    ?updated,
    ?photos,
    ?curves,
    if (summary.linked > 0) s.beanstatsLinked(summary.linked),
    if (added == null) ...[
      if (summary.methods > 0) s.bqMethods(summary.methods),
      if (summary.grinders > 0) s.bqGrinders(summary.grinders),
      if (summary.waters > 0) s.bqWaters(summary.waters),
      if (summary.roasters + summary.tools > 0)
        s.beanstatsCatalog(summary.roasters, summary.tools),
    ],
  ];
  return parts.isEmpty ? s.bqNothingNew : parts.join(', ');
}

enum JournalImportSource { beanconqueror, beanstats }

Future<void> importJournal(
  BuildContext context,
  JournalRepository repository,
  AppServices services,
  JournalImportSource source,
) async {
  final summary = await switch (source) {
    JournalImportSource.beanconqueror => importFromBeanconqueror(
      context,
      repository: repository,
      photos: services.photos,
      folder: services.exportFolder,
    ),
    JournalImportSource.beanstats => importFromBeanstats(
      context,
      repository: repository,
      photos: services.photos,
    ),
  };
  if (summary != null && context.mounted) {
    showMessage(
      context,
      bqSummaryMessage(AppLocalizations.of(context), summary),
    );
  }
}

/// Where an export is read from.
enum _BqSource { folder, file }

/// Lets the user pick a BeanConqueror export, shows what importing it
/// adds and imports it. With [folder] (Android), the export folder itself
/// can be picked, curves and photos included; otherwise, or by choice, a
/// file. Returns what was added, or null.
Future<BqImportSummary?> importFromBeanconqueror(
  BuildContext context, {
  required JournalRepository repository,
  PhotoStore? photos,
  ExportFolder? folder,
}) async {
  final s = AppLocalizations.of(context);
  final source = folder == null
      ? _BqSource.file
      : await showModalBottomSheet<_BqSource>(
          context: context,
          showDragHandle: true,
          builder: (context) => const _SourceSheet(),
        );
  if (source == null || !context.mounted) return null;
  return ImportWorkspace.run((workspace) async {
    final ImportPreview? preview;
    try {
      if (source == _BqSource.folder) {
        final uri = await folder!.pick();
        if (uri == null || !context.mounted) return null;
        preview = await _whileReading(
          context,
          () async => workspace.folder(
            folder,
            uri,
            await repository.beanconqueror.beanconquerorJournal(),
          ),
        );
      } else {
        final copy = await pickImportDocument(allowZip: true);
        if (copy == null || !context.mounted) return null;
        preview = await _whileReading(
          context,
          () async => workspace.document(
            copy,
            await repository.beanconqueror.beanconquerorJournal(),
          ),
        );
      }
    } on BqArchiveException {
      if (context.mounted) showMessage(context, s.bqNotAnExport);
      return null;
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.importData);
      if (context.mounted) showOperationError(context, error, s.bqImportFailed);
      return null;
    }
    if (!context.mounted) return null;
    final ready = preview;
    if (ready == null) {
      showMessage(context, s.bqFolderNoExport);
      return null;
    }
    return Navigator.of(context).push<BqImportSummary>(
      MaterialPageRoute(
        builder: (_) => BeanconquerorImportPage(
          plan: ready.plan,
          repository: repository,
          photos: photos,
          extra: ready.extra,
        ),
      ),
    );
  });
}

Future<BqImportSummary?> importFromBeanstats(
  BuildContext context, {
  required JournalRepository repository,
  PhotoStore? photos,
}) async {
  final s = AppLocalizations.of(context);
  return ImportWorkspace.run((workspace) async {
    try {
      final copy = await pickImportDocument(allowZip: false);
      if (copy == null || !context.mounted) return null;
      final backup = await _whileReading(
        context,
        () async => workspace.beanstats(
          copy,
          await repository.beanstats.beanconquerorJournal(),
        ),
      );
      if (!context.mounted) return null;
      return await Navigator.of(context).push<BqImportSummary>(
        MaterialPageRoute(
          builder: (_) => BeanconquerorImportPage(
            plan: backup.plan,
            repository: repository,
            photos: photos,
            extra: backup,
            beanstats: true,
          ),
        ),
      );
    } on FormatException {
      if (context.mounted) showMessage(context, s.beanstatsInvalid);
      return null;
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.importData);
      if (context.mounted) showOperationError(context, error, s.bqImportFailed);
      return null;
    }
  });
}

/// Runs [work] behind a dialog that says the export is being read, so the
/// screen does not sit still while a large export is listed and decoded.
Future<T> _whileReading<T>(
  BuildContext context,
  Future<T> Function() work,
) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final text = AppLocalizations.of(context).bqReadingExport;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => PopScope(
        canPop: false,
        child: AlertDialog(
          key: const ValueKey('bq-reading-export'),
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 24),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      ),
    ),
  );
  try {
    return await work();
  } finally {
    if (navigator.mounted) navigator.pop();
  }
}

/// The export folder, recommended, or a file.
class _SourceSheet extends StatelessWidget {
  const _SourceSheet();

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            key: const ValueKey('bq-source-folder'),
            leading: const Icon(Icons.folder_open_rounded),
            title: Text(s.bqSourceFolder),
            subtitle: Text(s.bqHowTo),
            onTap: () => Navigator.pop(context, _BqSource.folder),
          ),
          ListTile(
            key: const ValueKey('bq-source-file'),
            leading: const Icon(Icons.insert_drive_file_outlined),
            title: Text(s.bqSourceFile),
            subtitle: Text(s.bqSourceFileHint),
            onTap: () => Navigator.pop(context, _BqSource.file),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// What an import will add, with the photos to bring along, and the button
/// that imports it.
class BeanconquerorImportPage extends StatefulWidget {
  const BeanconquerorImportPage({
    super.key,
    required this.plan,
    required this.repository,
    this.photos,
    this.extra,
    this.beanstats = false,
    this.pickFiles = pickImportAttachments,
  });

  final bool beanstats;
  final BqImportPlan plan;
  final JournalRepository repository;

  /// Curves and photos that came with the export: its folder, or a ZIP of
  /// it.
  final BqExtraFiles? extra;

  /// Photo folder; without it photos are not offered.
  final PhotoStore? photos;

  /// Opens the file picker for photos and flow profiles; tests pass their
  /// own.
  final Future<List<XFile>> Function() pickFiles;

  @override
  State<BeanconquerorImportPage> createState() =>
      _BeanconquerorImportPageState();
}

class _BeanconquerorImportPageState extends State<BeanconquerorImportPage> {
  late final attachments = ImportAttachments(
    widget.plan,
    widget.extra,
    widget.photos,
  );
  bool picking = false;
  bool importing = false;
  (ImportStage, int?, int?)? progress;
  BqImportPlan get plan => widget.plan;

  @override
  void dispose() {
    if (!picking && !importing) unawaited(attachments.close());
    super.dispose();
  }

  Future<void> _pickFiles() async {
    if (picking || importing) return;
    setState(() => picking = true);
    try {
      final files = await widget.pickFiles();
      if (mounted) await attachments.add(files);
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.importData);
      if (mounted) {
        showOperationError(
          context,
          error,
          AppLocalizations.of(context).bqImportFailed,
        );
      }
    } finally {
      if (mounted) {
        setState(() => picking = false);
      } else {
        await attachments.close();
      }
    }
  }

  Future<void> _import() async {
    if (picking || importing) return;
    setState(() => importing = true);
    try {
      final summary = await attachments.save(
        widget.beanstats
            ? widget.repository.beanstats
            : widget.repository.beanconqueror,
        (stage, [done, total]) {
          if (mounted) setState(() => progress = (stage, done, total));
        },
      );
      await attachments.close();
      if (mounted) Navigator.pop(context, summary);
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.importData);
      if (!mounted) {
        await attachments.close();
        return;
      }
      setState(() {
        importing = false;
        progress = null;
      });
      showOperationError(
        context,
        error,
        AppLocalizations.of(context).bqImportFailed,
      );
    }
  }

  Iterable<Widget> _coffeeChanges(AppLocalizations s) sync* {
    String grams(double? value) =>
        value == null ? s.unknownStock : formatGrams(value, s.localeName);
    final choices = attachments.choices;
    final changes = plan.changedCoffees;
    if (changes.any((c) => c.beanstats?.conflicts.isNotEmpty == true)) {
      yield const Divider(height: 32);
      yield Text(s.beanstatsConflicts);
    }
    for (final change in changes) {
      final sync = change.beanstats;
      if (sync == null) continue;
      final coffee = change.planned;
      final before = sync.before;
      final frozen = coffee.portions.fold(0.0, (n, p) => n + p.grams);
      final fields = <BeanstatsField, String>{
        BeanstatsField.details: before.name == coffee.name
            ? s.beanstatsDetails
            : '${before.name} → ${coffee.name}',
        BeanstatsField.stock: [
          '${s.bag}  ${grams(before.remaining)} → ${grams(coffee.lot.remainingGrams)}',
          if (before.frozen > 0 || frozen > 0)
            '${s.frozen}  ${grams(before.frozen)} → ${grams(frozen)}',
        ].join('\n'),
        BeanstatsField.photo: s.bagPhoto,
      };
      yield Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Text(
          before.name,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      );
      for (final field in sync.automatic) {
        yield Text(fields[field]!);
      }
      for (final field in sync.conflicts) {
        final key = (change.localId, field);
        yield CheckboxListTile(
          key: ValueKey(key),
          contentPadding: EdgeInsets.zero,
          title: Text(fields[field]!),
          subtitle: Text(
            choices.contains(key) ? s.beanstatsUseSource : 'HolyBeans',
          ),
          value: choices.contains(key),
          onChanged: importing || picking
              ? null
              : (value) => setState(() {
                  if (value == true) {
                    choices.add(key);
                  } else {
                    choices.remove(key);
                  }
                }),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    int count<T>(List<T> rows, bool Function(T) test) =>
        rows.where(test).length;
    final added = [
      (Icons.coffee_outlined, plan.coffees.length, s.bqCoffees),
      (
        Icons.history_rounded,
        plan.brews.length + plan.cafeDrinks.length,
        s.bqBrews,
      ),
      (
        Icons.coffee_maker_outlined,
        count(plan.methods, (row) => row.reuseId == null),
        s.bqMethods,
      ),
      (
        Icons.blender_outlined,
        count(plan.grinders, (row) => row.reuseId == null),
        s.bqGrinders,
      ),
      (
        Icons.water_drop_outlined,
        count(plan.waters, (row) => row.reuseId == null),
        s.bqWaters,
      ),
    ];
    final reused =
        count(plan.methods, (row) => row.reuseId != null) +
        count(plan.grinders, (row) => row.reuseId != null) +
        count(plan.waters, (row) => row.reuseId != null);
    final frozen = count(plan.coffees, (row) => row.portion != null);
    final archived = count(plan.coffees, (row) => row.archivedAtMs != null);
    final skipped = plan.skipped.values.fold(0, (sum, n) => sum + n);
    final notes = [
      if (plan.aliases.isNotEmpty) s.beanstatsLinked(plan.aliases.length),
      if (plan.roasters.isNotEmpty || plan.tools.isNotEmpty)
        s.beanstatsCatalog(plan.roasters.length, plan.tools.length),
      if (plan.skippedCafeBrews > 0)
        s.beanstatsCafeSkipped(plan.skippedCafeBrews),
      if (widget.beanstats && plan.coffees.any((c) => c.portions.isNotEmpty))
        s.beanstatsPortions(
          plan.coffees.fold<int>(0, (n, c) => n + c.portions.length),
        ),
      if (reused > 0) s.bqReused(reused),
      if (frozen > 0) s.bqFrozen(frozen),
      if (archived > 0) s.bqArchived(archived),
      if (skipped > 0) s.bqSkipped(skipped),
      if ((widget.beanstats ? 0 : plan.changedCoffees.length) +
              plan.changedBrews.length
          case final changed when changed > 0)
        widget.beanstats
            ? s.beanstatsChangedBrews(changed)
            : s.bqChanged(changed),
      if (plan.conflicts > 0) s.bqConflicts(plan.conflicts),
      if (plan.updates.isNotEmpty) s.bqUpdates(plan.updates.length),
      if (plan.warnings[BqWarning.brewWithoutBean] case final n?) s.bqNoBean(n),
      if (plan.warnings[BqWarning.missingDate] case final n?) s.bqNoDate(n),
    ];
    final photoNames = widget.photos == null
        ? const <String>{}
        : attachments.photoNames;
    final curveNames = plan.curveNames;
    int found(Set<String> names) => names.where(attachments.available).length;
    final complete =
        found(photoNames) == photoNames.length &&
        found(curveNames) == curveNames.length;

    final page = Scaffold(
      appBar: AppBar(
        title: Text(widget.beanstats ? s.beanstatsImport : s.bqImport),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (plan.isEmpty)
              Text(s.bqNothingNew, key: const ValueKey('bq-nothing-new'))
            else ...[
              Text(
                widget.beanstats ? s.beanstatsIntro : s.bqIntro,
                style: muted,
              ),
              const SizedBox(height: 12),
              for (final (icon, number, label) in added)
                if (number > 0)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(icon),
                    title: Text(label(number)),
                  ),
            ],
            for (final note in notes)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(note, style: muted),
              ),
            if (widget.beanstats) ..._coffeeChanges(s),
            if (photoNames.isNotEmpty || curveNames.isNotEmpty) ...[
              const Divider(height: 32),
              if (photoNames.isNotEmpty)
                Text(
                  s.bqPhotos(found(photoNames), photoNames.length),
                  key: const ValueKey('bq-photo-count'),
                  style: theme.textTheme.titleMedium,
                ),
              if (curveNames.isNotEmpty)
                Text(
                  s.bqCurves(found(curveNames), curveNames.length),
                  key: const ValueKey('bq-curve-count'),
                  style: theme.textTheme.titleMedium,
                ),
              const SizedBox(height: 4),
              Text(
                complete
                    ? s.bqFilesIncluded
                    : curveNames.isEmpty
                    ? s.bqPhotosHint
                    : s.bqFilesHint,
                key: const ValueKey('bq-files-hint'),
                style: muted,
              ),
              if (!widget.beanstats)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const ValueKey('bq-pick-files'),
                    onPressed: picking || importing ? null : _pickFiles,
                    icon: const Icon(Icons.attach_file_rounded),
                    label: Text(s.bqPickFiles),
                  ),
                ),
            ],
            const SizedBox(height: 24),
            FilledButton.icon(
              key: const ValueKey('bq-import'),
              onPressed: plan.isEmpty || picking || importing ? null : _import,
              icon: importing
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded),
              label: Text(importing ? s.bqImporting : s.bqImportAction),
            ),
            if (progress case (final stage, final done, final total))
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LinearProgressIndicator(
                      value: done == null || total == null || total == 0
                          ? null
                          : done / total,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      switch ((stage, done, total)) {
                        (ImportStage.photos, final done?, final total?) =>
                          s.bqPreparingPhotos(done, total),
                        (ImportStage.curves, final done?, final total?) =>
                          s.bqReadingCurves(done, total),
                        (ImportStage.photos, _, _) => s.bqImporting,
                        (ImportStage.curves, _, _) => s.bqReadingAllCurves,
                        (ImportStage.saving, _, _) => s.bqSavingImport,
                      },
                      key: ValueKey('bq-progress-${stage.name}'),
                      style: muted,
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
    return PopScope(canPop: !importing, child: page);
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/equipment_overview.dart';
import 'package:holybeans/data/repositories/equipment_presets.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/repositories/maintenance_repository.dart';
import 'package:holybeans/domain/journal_codes.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/cupping/cupping_sessions_page.dart';
import 'package:holybeans/ui/equipment/equipment_delete.dart';
import 'package:holybeans/ui/equipment/equipment_forms.dart';
import 'package:holybeans/ui/equipment/equipment_presets_page.dart';
import 'package:holybeans/ui/equipment/maintenance/maintenance_page.dart';
import 'package:holybeans/ui/equipment/maintenance/maintenance_progress.dart';
import 'package:holybeans/ui/equipment/method_tools_sheet.dart';
import 'package:holybeans/ui/equipment/piston/piston_page.dart';
import 'package:holybeans/ui/equipment/recipients_page.dart';
import 'package:holybeans/ui/equipment/tools_page.dart';
import 'package:holybeans/ui/equipment/water_profiles_page.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';
import 'package:intl/intl.dart';

enum EquipmentSection {
  methods,
  presets,
  grinders,
  tools,
  water,
  recipients,
  portafilters;

  IconData get icon => switch (this) {
    methods => Icons.coffee_maker_outlined,
    presets => Icons.bookmarks_outlined,
    grinders => Icons.blender_outlined,
    tools => Icons.construction_outlined,
    water => Icons.water_drop_outlined,
    recipients => Icons.local_cafe_outlined,
    portafilters => Icons.filter_alt_outlined,
  };
}

/// The equipment tab: brew methods, grinders and water profiles.
class EquipmentPage extends StatefulWidget {
  const EquipmentPage({
    super.key,
    required this.repository,
    required this.section,
    required this.onSectionChanged,
    required this.showArchived,
    this.onShowMethodBrews,
    this.onShowWaterBrews,
    this.onBrewWithMethod,
    this.onBrewWithPreset,
    this.addAction,
  });

  final JournalRepository repository;
  final EquipmentSection section;
  final ValueChanged<EquipmentSection> onSectionChanged;
  final bool showArchived;

  /// Opens the brew list filtered to a method name.
  final ValueChanged<BrewMethod>? onShowMethodBrews;
  final ValueChanged<WaterProfile>? onShowWaterBrews;

  /// Starts a new brew with a method preselected.
  final ValueChanged<BrewMethod>? onBrewWithMethod;
  final ValueChanged<PresetDetails>? onBrewWithPreset;
  final (String, VoidCallback)? addAction;

  @override
  State<EquipmentPage> createState() => _EquipmentPageState();
}

class _EquipmentPageState extends State<EquipmentPage> {
  late final Stream<List<BrewMethod>> methods = widget.repository.watchMethods(
    includeArchived: true,
  );
  late final Stream<List<Grinder>> grinders = widget.repository.watchGrinders(
    includeArchived: true,
  );

  /// Archived brews count too: a method's history includes them, as Stats
  /// does.
  late final brews = widget.repository.reads.watchEquipment();
  bool get showArchived => widget.showArchived;

  void _message(String value) {
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(value)));
    }
  }

  Future<void> _editMethod(BrewMethod method) async {
    final saved = await showMethodForm(context, widget.repository, method);
    if (saved != null && mounted) {
      _message(AppLocalizations.of(context).methodSaved);
    }
  }

  Future<void> _editGrinder(Grinder grinder) async {
    final saved = await showGrinderForm(context, widget.repository, grinder);
    if (saved != null && mounted) {
      _message(AppLocalizations.of(context).grinderSaved);
    }
  }

  Future<void> _archiveMethod(BrewMethod method) async {
    final s = AppLocalizations.of(context);
    try {
      await widget.repository.setMethodArchived(
        method.id,
        archived: method.archivedAtMs == null,
      );
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) showOperationError(context, error, s.saveFailed);
    }
  }

  Future<void> _archiveGrinder(Grinder grinder) async {
    final s = AppLocalizations.of(context);
    try {
      await widget.repository.setGrinderArchived(
        grinder.id,
        archived: grinder.archivedAtMs == null,
      );
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) showOperationError(context, error, s.saveFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final labels = [
      s.methods,
      s.equipmentPresets,
      s.grinders,
      s.methodTools,
      s.waterTab,
      s.recipients,
      s.portafilters,
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: Theme.of(context).colorScheme.surfaceContainerLowest,
                  borderRadius: BorderRadius.circular(14),
                  child: PopupMenuButton<EquipmentSection>(
                    key: const ValueKey('equipment-selector'),
                    position: PopupMenuPosition.under,
                    initialValue: widget.section,
                    onSelected: widget.onSectionChanged,
                    itemBuilder: (_) => [
                      for (final section in EquipmentSection.values)
                        PopupMenuItem(
                          value: section,
                          child: Row(
                            children: [
                              Icon(section.icon),
                              const SizedBox(width: 10),
                              Flexible(child: Text(labels[section.index])),
                            ],
                          ),
                        ),
                    ],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 13,
                      ),
                      child: Row(
                        children: [
                          Icon(widget.section.icon, size: 21),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              labels[widget.section.index],
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                          const Icon(Icons.unfold_more_rounded),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.addAction case (final label, final addEquipment)) ...[
                const SizedBox(width: 10),
                MediaQuery.sizeOf(context).width <
                        MediaQuery.textScalerOf(context).scale(300)
                    ? IconButton.filled(
                        key: const ValueKey('equipment-add'),
                        tooltip: label,
                        onPressed: addEquipment,
                        icon: const Icon(Icons.add_rounded),
                      )
                    : Tooltip(
                        message: label,
                        child: FilledButton.icon(
                          key: const ValueKey('equipment-add'),
                          onPressed: addEquipment,
                          icon: const Icon(Icons.add_rounded),
                          label: Text(s.addEquipment),
                        ),
                      ),
              ],
            ],
          ),
        ),

        Expanded(
          child: switch (widget.section) {
            EquipmentSection.presets => EquipmentPresetList(
              repository: widget.repository,
              onBrew: widget.onBrewWithPreset,
            ),
            EquipmentSection.portafilters => RecipientsList(
              key: const ValueKey('portafilters-list'),
              repository: widget.repository,
              showArchived: showArchived,
              isPortafilter: true,
            ),
            EquipmentSection.recipients => RecipientsList(
              repository: widget.repository,
              showArchived: showArchived,
            ),
            EquipmentSection.tools => ToolsList(
              repository: widget.repository,
              showArchived: showArchived,
            ),
            EquipmentSection.water => WaterProfilesList(
              onShowBrews: widget.onShowWaterBrews,
              repository: widget.repository,
              showArchived: showArchived,
            ),
            _ => StreamBuilder<List<BrewMethod>>(
              stream: methods,
              builder: (context, methodSnapshot) =>
                  StreamBuilder<List<Grinder>>(
                    stream: grinders,
                    builder: (context, grinderSnapshot) {
                      if (methodSnapshot.hasError || grinderSnapshot.hasError) {
                        return Center(child: Text(s.dataError));
                      }
                      if (!methodSnapshot.hasData || !grinderSnapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return StreamBuilder<EquipmentOverview>(
                        stream: brews,
                        builder: (context, brewSnapshot) =>
                            brewSnapshot.hasError
                            ? Center(child: Text(s.dataError))
                            : !brewSnapshot.hasData
                            ? const Center(child: CircularProgressIndicator())
                            : _EquipmentSectionList(
                                repository: widget.repository,
                                section: widget.section,
                                methods: methodSnapshot.data!,
                                grinders: grinderSnapshot.data!,
                                usage:
                                    brewSnapshot.data ??
                                    (methods: const {}, grinders: const {}),
                                onShowMethodBrews: widget.onShowMethodBrews,
                                onBrewWithMethod: widget.onBrewWithMethod,
                                showArchived: showArchived,
                                onEditMethod: _editMethod,
                                onArchiveMethod: _archiveMethod,
                                onEditGrinder: _editGrinder,
                                onArchiveGrinder: _archiveGrinder,
                                onManageTools: (method) => showMethodTools(
                                  context,
                                  widget.repository,
                                  method,
                                ),
                              ),
                      );
                    },
                  ),
            ),
          },
        ),
      ],
    );
  }
}

class _EquipmentSectionList extends StatelessWidget {
  const _EquipmentSectionList({
    required this.repository,
    required this.section,
    required this.methods,
    required this.grinders,
    required this.usage,
    required this.showArchived,
    required this.onShowMethodBrews,
    required this.onBrewWithMethod,
    required this.onEditMethod,
    required this.onArchiveMethod,
    required this.onEditGrinder,
    required this.onArchiveGrinder,
    required this.onManageTools,
  });

  final JournalRepository repository;
  final EquipmentSection section;
  final List<BrewMethod> methods;
  final List<Grinder> grinders;
  final EquipmentOverview usage;
  final bool showArchived;
  final ValueChanged<BrewMethod>? onShowMethodBrews;
  final ValueChanged<BrewMethod>? onBrewWithMethod;
  final ValueChanged<BrewMethod> onEditMethod;
  final ValueChanged<BrewMethod> onArchiveMethod;
  final ValueChanged<Grinder> onEditGrinder;
  final ValueChanged<Grinder> onArchiveGrinder;
  final ValueChanged<BrewMethod> onManageTools;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    if (section == EquipmentSection.methods) {
      // The methods in use first, by their last brew; unused ones after,
      // by name.
      final lastUse = {
        for (final entry in usage.methods.entries)
          entry.key: entry.value.lastMs ?? -1,
      };
      final visible =
          methods
              .where(
                (method) =>
                    method.templateType != 'cupping' &&
                    (showArchived || method.archivedAtMs == null),
              )
              .toList()
            ..sort((a, b) {
              final byUse = (lastUse[b.id] ?? -1).compareTo(
                lastUse[a.id] ?? -1,
              );
              return byUse != 0
                  ? byUse
                  : a.name.toLowerCase().compareTo(b.name.toLowerCase());
            });
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        itemCount: visible.length + 1,
        separatorBuilder: (context, index) => const SizedBox(height: 2),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CuppingEntry(repository: repository),
                if (visible.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 14, bottom: 4),
                    child: Semantics(
                      header: true,
                      child: Text(
                        s.myMethods,
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
              ],
            );
          }
          final method = visible[index - 1];
          return _MethodCard(
            maintenance: supportsMaintenance(method)
                ? repository.maintenance
                : null,
            method: method,
            use:
                usage.methods[method.id] ??
                (count: 0, rating: null, lastMs: null),
            onEdit: () => onEditMethod(method),
            onPiston:
                method.machine == 'meticulous' && method.machineAddress != null
                ? () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PistonPage(
                        repository: repository.piston,
                        methodId: method.id,
                        address: method.machineAddress!,
                        name: method.name,
                      ),
                    ),
                  )
                : null,
            onManageTools: () => onManageTools(method),
            onArchive: () => onArchiveMethod(method),
            onDelete: () => deleteEquipmentAfterConfirming(
              context,
              name: method.name,
              check: () => repository.methodDeletionBlockers(method.id),
              delete: () => repository.deleteUnusedMethod(method.id),
            ),
            onBrewWith: method.archivedAtMs == null && onBrewWithMethod != null
                ? () => onBrewWithMethod!(method)
                : null,
            onShowBrews: onShowMethodBrews == null
                ? null
                : () => onShowMethodBrews!(method),
          );
        },
      );
    }

    final visible = grinders
        .where((grinder) => showArchived || grinder.archivedAtMs == null)
        .toList();
    if (visible.isEmpty) return Center(child: Text(s.noGrinders));
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
      itemCount: visible.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final grinder = visible[index];
        final use =
            usage.grinders[grinder.id] ??
            (
              brewCount: 0,
              lastBrewedAtMs: null,
              usualSettings: const <({String method, String setting})>[],
            );
        final details = <String>[
          if (use.brewCount > 0)
            [
              s.brewsCount(use.brewCount),
              if (use.lastBrewedAtMs case final last?)
                '${s.lastUsed} ${formatRegionalDate(DateTime.fromMillisecondsSinceEpoch(last), regionalLocale)}',
            ].join(', '),
          if (use.usualSettings.isNotEmpty)
            s.grinderUsualSettings(
              [
                for (final usual in use.usualSettings.take(3))
                  '${usual.method} ${usual.setting}',
              ].join(', '),
            ),
          if (grinder.notes?.isNotEmpty == true) grinder.notes!,
          if (grinder.archivedAtMs != null) s.archivedStatus,
        ];
        return Card(
          key: ValueKey('grinder-card-${grinder.id}'),
          child: ListTile(
            title: Text(
              grinder.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            // Whole: the usual setting per method is what it is read for.
            subtitle: details.isEmpty ? null : Text(details.join('\n')),
            onTap: () => onEditGrinder(grinder),
            trailing: PopupMenuButton<String>(
              tooltip: s.actions,
              onSelected: (value) => value == 'edit'
                  ? onEditGrinder(grinder)
                  : onArchiveGrinder(grinder),
              itemBuilder: (context) => [
                PopupMenuItem(value: 'edit', child: Text(s.editGrinder)),
                PopupMenuItem(
                  value: 'archive',
                  child: Text(
                    grinder.archivedAtMs == null
                        ? s.archiveGrinder
                        : s.restoreGrinder,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// A method with its style and jug, how much it is used and its rating,
/// its menu and the buttons to brew with it or see its brews.
class _MethodCard extends StatelessWidget {
  const _MethodCard({
    required this.method,
    required this.use,
    required this.onEdit,
    required this.onManageTools,
    this.onPiston,
    required this.maintenance,
    required this.onArchive,
    required this.onDelete,
    required this.onBrewWith,
    required this.onShowBrews,
  });

  final BrewMethod method;

  /// The method's brews.
  final MethodUse use;
  final VoidCallback onEdit;
  final VoidCallback onManageTools;
  final VoidCallback? onPiston;
  final MaintenanceRepository? maintenance;
  final VoidCallback onArchive;
  final VoidCallback onDelete;
  final VoidCallback? onBrewWith;
  final VoidCallback? onShowBrews;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    void openMaintenance() => Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            MaintenancePage(repository: maintenance!, method: method),
      ),
    );
    final number = NumberFormat('0.#', regionalLocale.toString());
    final details = <String>[
      if (method.category != null) _styleLabel(s, method.category!),
      if (method.vesselGrams case final jug?)
        '${method.vesselName ?? s.methodJug} (${number.format(jug)} g)',
      if (method.archivedAtMs != null) s.archivedStatus,
    ];
    return Card(
      key: ValueKey('method-card-${method.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            minVerticalPadding: 0,
            visualDensity: const VisualDensity(vertical: -2),
            title: Text(
              method.name,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: details.isEmpty
                ? null
                : Text(
                    details.join(', '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
            onTap: onEdit,
            trailing: PopupMenuButton<String>(
              tooltip: s.actions,
              onSelected: (value) => switch (value) {
                'edit' => onEdit(),
                'tools' => onManageTools(),
                'maintenance' => openMaintenance(),
                'piston' => onPiston?.call(),
                'delete' => onDelete(),
                _ => onArchive(),
              },
              itemBuilder: (context) => [
                PopupMenuItem(value: 'edit', child: Text(s.editMethod)),
                PopupMenuItem(value: 'tools', child: Text(s.manageMethodTools)),
                if (maintenance != null)
                  PopupMenuItem(
                    value: 'maintenance',
                    child: Text(s.maintenanceTitle),
                  ),
                if (onPiston != null)
                  PopupMenuItem(value: 'piston', child: Text(s.pistonTitle)),
                PopupMenuItem(
                  value: 'archive',
                  child: Text(
                    method.archivedAtMs == null
                        ? s.archiveMethod
                        : s.restoreMethod,
                  ),
                ),
                PopupMenuItem(value: 'delete', child: Text(s.deleteMethod)),
              ],
            ),
          ),
          if (onPiston != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: ValueKey('piston-method-${method.id}'),
                  onPressed: onPiston,
                  icon: const Icon(Icons.monitor_heart_outlined),
                  label: Text(s.pistonTitle),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: StatGrid(
              key: ValueKey('method-stats-${method.id}'),
              items: [
                StatItem(s.statsBrews, number.format(use.count)),
                StatItem(
                  s.methodAverage,
                  use.rating == null ? '—' : number.format(use.rating),
                ),
                StatItem(
                  s.lastUsed,
                  use.lastMs == null
                      ? '—'
                      : DateFormat.MMMd(regionalLocale.toString()).format(
                          DateTime.fromMillisecondsSinceEpoch(use.lastMs!),
                        ),
                ),
              ],
            ),
          ),
          if (maintenance case final repository?)
            MaintenanceView(
              repository: repository,
              methodId: method.id,
              builder: (rows) {
                final first = rows.firstOrNull;
                if (first == null || !first.reminder.enabled) {
                  return const SizedBox.shrink();
                }
                return MaintenanceSummary(
                  progress: first,
                  onTap: openMaintenance,
                );
              },
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Row(
              children: [
                if (onBrewWith case final onBrewWith?)
                  Expanded(
                    child: FilledButton.tonalIcon(
                      key: ValueKey('brew-with-method-${method.id}'),
                      onPressed: onBrewWith,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      icon: const Icon(Icons.coffee_maker_outlined),
                      label: Text(s.actionBrew),
                    ),
                  ),
                if (onShowBrews case final onShowBrews? when use.count > 0)
                  Expanded(
                    child: TextButton.icon(
                      key: ValueKey('method-brews-${method.id}'),
                      onPressed: onShowBrews,
                      icon: const Icon(Icons.history_rounded),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      label: Text(s.navHistory),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _styleLabel(AppLocalizations strings, String code) =>
    switch (MethodCategory.fromCode(code, allowLegacy: true)) {
      MethodCategory.espresso => strings.styleEspresso,
      // Percolation is no longer offered: methods that kept it read as pour
      // overs, which is how they brew.
      MethodCategory.pourover => strings.stylePourover,
      MethodCategory.immersion => strings.styleImmersion,
      null => code,
    };

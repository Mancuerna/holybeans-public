import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/equipment_overview.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/equipment/equipment_delete.dart';
import 'package:holybeans/ui/equipment/water_calculator_page.dart';
import 'package:holybeans/ui/equipment/water_chart.dart';
import 'package:holybeans/ui/equipment/water_choices.dart';
import 'package:holybeans/ui/equipment/water_comparison.dart';
import 'package:holybeans/ui/equipment/water_preparation.dart';
import 'package:holybeans/ui/equipment/water_profile_card.dart';
import 'package:holybeans/ui/equipment/water_profile_form.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:holybeans/ui/equipment/water_stocks.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';

/// Reusable water recipes used by brews, listed inside the equipment tab.
class WaterProfilesList extends StatefulWidget {
  const WaterProfilesList({
    super.key,
    required this.repository,
    required this.showArchived,
    this.onShowBrews,
  });

  final JournalRepository repository;
  final bool showArchived;
  final ValueChanged<WaterProfile>? onShowBrews;

  @override
  State<WaterProfilesList> createState() => _WaterProfilesListState();
}

class _WaterProfilesListState extends State<WaterProfilesList> {
  late final Stream<List<WaterProfile>> profiles = widget.repository
      .watchWaterProfiles(includeArchived: true);

  late final usage = widget.repository.reads.watchWaterUses();

  bool graph = false;
  bool references = false;
  final picked = <WaterPreset>{};

  Future<void> _compare(List<WaterProfile> visible, [WaterProfile? initial]) =>
      Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => WaterComparisonPage(
            profiles: visible,
            initial: initial,
            references: graph && (references || visible.isEmpty)
                ? picked.toList()
                : const [],
          ),
        ),
      );

  Future<void> _addReference() async {
    final ref = await pickWater(context, const []);
    if (mounted && ref is WaterPreset) {
      setState(() {
        picked.add(ref);
        references = true;
      });
    }
  }

  Future<void> _edit(WaterProfile profile) async {
    final result = await showWaterProfileForm(
      context,
      widget.repository,
      existing: profile,
    );
    if (result != null && mounted) {
      _message(AppLocalizations.of(context).waterProfileSaved);
    }
  }

  Future<void> _archive(WaterProfile profile) async {
    final strings = AppLocalizations.of(context);
    try {
      await widget.repository.setWaterProfileArchived(
        profile.id,
        archived: profile.archivedAtMs == null,
      );
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        showOperationError(context, error, strings.saveFailed);
      }
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context);
    return StreamBuilder<List<WaterProfile>>(
      stream: profiles,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text(strings.dataError));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final visible = snapshot.data!
            .where(
              (profile) => widget.showArchived || profile.archivedAtMs == null,
            )
            .toList();
        final largeText = MediaQuery.textScalerOf(context).scale(10) > 13;
        final graphLabel = graph ? strings.waterList : strings.waterGraph;
        final graphIcon = Icon(
          graph ? Icons.list : Icons.scatter_plot_outlined,
        );
        void toggleGraph() => setState(() => graph = !graph);
        return LayoutBuilder(
          builder: (context, constraints) {
            final sideBySide =
                constraints.maxHeight < 250 &&
                constraints.maxWidth >= 620 &&
                !largeText;
            final calculator = Card(
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: ListTile(
                key: const ValueKey('open-water-calculator'),
                contentPadding: const EdgeInsetsDirectional.only(
                  start: 16,
                  end: 8,
                ),
                leading: const Icon(Icons.calculate_outlined),
                title: Text(strings.waterCalculator),
                trailing: sideBySide
                    ? null
                    : const Icon(Icons.chevron_right_rounded),
                onTap: () => showWaterCalculator(context, widget.repository),
              ),
            );
            final header = Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  calculator,
                  Wrap(
                    alignment: WrapAlignment.spaceEvenly,
                    children: [
                      if (!graph)
                        TextButton.icon(
                          key: const ValueKey('open-water-stocks'),
                          onPressed: () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => const WaterStocksPage(),
                            ),
                          ),
                          icon: const Icon(Icons.science_outlined),
                          label: Text(strings.waterStocks),
                        ),
                      if (graph)
                        TextButton.icon(
                          key: const ValueKey('open-water-compare'),
                          onPressed: () => _compare(visible),
                          icon: const Icon(Icons.compare_arrows),
                          label: Text(strings.waterCompare),
                        ),
                      TextButton.icon(
                        key: const ValueKey('toggle-water-graph'),
                        onPressed: toggleGraph,
                        icon: graphIcon,
                        label: Text(graphLabel),
                      ),
                    ],
                  ),
                ],
              ),
            );
            final list = CustomScrollView(
              key: PageStorageKey('water-profiles-$graph-$sideBySide'),
              slivers: [
                if (!sideBySide) SliverToBoxAdapter(child: header),
                if (graph)
                  SliverToBoxAdapter(child: _graph(visible, strings))
                else
                  _list(visible, strings),
              ],
            );
            if (!sideBySide) return list;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 300,
                  child: SingleChildScrollView(child: header),
                ),
                Expanded(child: list),
              ],
            );
          },
        );
      },
    );
  }

  Widget _list(List<WaterProfile> visible, AppLocalizations s) {
    if (visible.isEmpty) {
      return SliverToBoxAdapter(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            widget.showArchived ? s.noWaterProfiles : s.noActiveWaterProfiles,
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return StreamBuilder<Map<String, WaterUse>>(
      stream: usage,
      builder: (context, snapshot) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
        sliver: SliverList.separated(
          itemCount: visible.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) => WaterProfileCard(
            key: ValueKey(visible[index].id),
            profile: visible[index],
            usage: snapshot.data?[visible[index].id],
            onShowBrews: widget.onShowBrews == null
                ? null
                : () => widget.onShowBrews!(visible[index]),
            onEdit: () => _edit(visible[index]),
            onArchive: () => _archive(visible[index]),
            onDelete: () => deleteEquipmentAfterConfirming(
              context,
              name: visible[index].name,
              check: () => widget.repository.waterProfileDeletionBlockers(
                visible[index].id,
              ),
              delete: () =>
                  widget.repository.deleteUnusedWaterProfile(visible[index].id),
            ),
            onCalculate: () => showWaterCalculator(
              context,
              widget.repository,
              initialWater: visible[index],
            ),
            onCompare: () => _compare(visible, visible[index]),
            onTarget: () => showWaterCalculator(
              context,
              widget.repository,
              targetWater: visible[index],
            ),
            onPrepare: visible[index].recipeJson == null
                ? null
                : () => prepareWater(context, visible[index]),
            onRecipe: visible[index].recipeJson == null
                ? null
                : () => showWaterCalculator(
                    context,
                    widget.repository,
                    seed: WaterRecipe.fromJson(visible[index].recipeJson!),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _graph(List<WaterProfile> visible, AppLocalizations s) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 96),
    child: Column(
      children: [
        if (visible.isNotEmpty)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.waterReferences),
            value: references,
            onChanged: (value) => setState(() => references = value),
          ),
        Wrap(
          spacing: 6,
          children: [
            ActionChip(
              key: const ValueKey('water-pick-reference'),
              avatar: const Icon(Icons.add),
              label: Text(s.waterChartPick),
              onPressed: _addReference,
            ),
            if (references || visible.isEmpty) ...[
              for (final ref in picked)
                InputChip(
                  label: Text(presetLabel(s, ref)),
                  onDeleted: () => setState(() {
                    picked.remove(ref);
                    if (picked.isEmpty) references = false;
                  }),
                ),
              if (picked.isNotEmpty)
                ActionChip(
                  label: Text(s.waterChartAll),
                  onPressed: () => setState(picked.clear),
                ),
            ],
          ],
        ),
        WaterChart(
          points: [
            for (final profile in visible)
              WaterChartPoint(
                id: profile.id,
                label: profile.name,
                water: compositionOf(profile),
              ),
            if (references || visible.isEmpty)
              for (final preset in picked.isEmpty ? WaterPreset.values : picked)
                WaterChartPoint(
                  id: 'preset-${preset.name}',
                  label: presetLabel(s, preset),
                  water: preset.composition,
                  kind: WaterPointKind.reference,
                ),
          ],
          onPoint: (point) async {
            final profile = visible.where((p) => p.id == point.id).firstOrNull;
            if (profile != null) {
              await _edit(profile);
            } else {
              final preset = WaterPreset.values.singleWhere(
                (p) => point.id == 'preset-${p.name}',
              );
              final doses = preset.gramsPerLitre(CalciumForm.dihydrate);
              await showWaterCalculator(
                context,
                widget.repository,
                seed: WaterRecipe(
                  litres: 1,
                  calcium: CalciumForm.dihydrate,
                  mode: WaterCalculationMode.preset,
                  base: WaterComposition.distilled(),
                  baseSource: WaterBaseSource.distilled,
                  target: preset.composition,
                  presetId: preset.name,
                  grams: doses,
                  availableSalts: doses.keys.toSet(),
                ),
              );
            }
          },
        ),
      ],
    ),
  );
}

/// Opens the shared create/edit form and returns the saved profile.

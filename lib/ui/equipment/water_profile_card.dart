import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/equipment_overview.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/motion.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:intl/intl.dart';

class WaterProfileCard extends StatelessWidget {
  const WaterProfileCard({
    super.key,
    required this.profile,
    required this.onEdit,
    required this.onArchive,
    required this.onCalculate,
    this.onDelete,
    this.onRecipe,
    this.onPrepare,
    this.onCompare,
    this.onTarget,
    this.usage,
    this.onShowBrews,
  });

  final WaterProfile profile;
  final VoidCallback onEdit;
  final VoidCallback onArchive;
  final VoidCallback onCalculate;
  final VoidCallback? onDelete;
  final VoidCallback? onRecipe;
  final VoidCallback? onPrepare;
  final VoidCallback? onCompare;
  final VoidCallback? onTarget;
  final WaterUse? usage;
  final VoidCallback? onShowBrews;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final water = compositionOf(profile);
    final compact = MediaQuery.sizeOf(context).height < 460;
    final canTarget = water.gh != null && water.kh != null;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onEdit,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(
                        profile.name,
                        // Like the titles of the other equipment cards.
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  if (compact && water.conflictingGh)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Tooltip(
                        message: s.waterConflict,
                        child: Icon(
                          Icons.warning_amber_rounded,
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  _menu(s),
                ],
              ),
              if (!compact && water.conflictingGh)
                Row(
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      color: Theme.of(context).colorScheme.error,
                      size: 18,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        s.waterConflict,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ],
                ),
              _WaterSummary(profile: profile),
              Wrap(
                spacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (onPrepare != null || (canTarget && onTarget != null))
                    FilledButton.tonalIcon(
                      key: ValueKey('water-prepare-${profile.id}'),
                      icon: Icon(
                        onPrepare == null
                            ? Icons.calculate_outlined
                            : Icons.scale_outlined,
                      ),
                      onPressed: onPrepare ?? onTarget,
                      label: Text(
                        onPrepare == null ? s.waterRecreate : s.waterPrepare,
                      ),
                    ),
                  if (onCompare != null)
                    TextButton.icon(
                      key: ValueKey('water-compare-${profile.id}'),
                      icon: const Icon(Icons.compare_arrows),
                      label: Text(s.waterCompare),
                      onPressed: onCompare,
                    ),
                ],
              ),
              if (profile.notes?.isNotEmpty == true)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    profile.notes!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              if (usage case final use? when use.count > 0)
                _JournalSummary(
                  id: profile.id,
                  use: use,
                  onShowBrews: onShowBrews,
                ),
              if (profile.archivedAtMs != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(s.archivedStatus),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _menu(AppLocalizations strings) => PopupMenuButton<String>(
    tooltip: strings.actions,
    onSelected: (value) {
      switch (value) {
        case 'edit':
          onEdit();
        case 'calculate':
          onCalculate();
        case 'target':
          onTarget?.call();
        case 'recipe':
          onRecipe?.call();
        case 'delete':
          onDelete?.call();
        default:
          onArchive();
      }
    },
    itemBuilder: (context) => [
      PopupMenuItem(value: 'edit', child: Text(strings.editWaterProfile)),
      PopupMenuItem(value: 'calculate', child: Text(strings.waterUseInitial)),
      if (onTarget != null)
        PopupMenuItem(value: 'target', child: Text(strings.waterUseTarget)),
      if (onRecipe != null)
        PopupMenuItem(value: 'recipe', child: Text(strings.waterRecipeOpen)),
      PopupMenuItem(
        value: 'archive',
        child: Text(
          profile.archivedAtMs == null
              ? strings.archiveWaterProfile
              : strings.restoreWaterProfile,
        ),
      ),
      if (onDelete != null)
        PopupMenuItem(value: 'delete', child: Text(strings.deleteWaterProfile)),
    ],
  );
}

class _JournalSummary extends StatelessWidget {
  const _JournalSummary({
    required this.id,
    required this.use,
    required this.onShowBrews,
  });
  final String id;
  final WaterUse use;
  final VoidCallback? onShowBrews;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final number = NumberFormat('0.##', regionalLocale.toString());
    final duration = motionDuration(context, const Duration(milliseconds: 200));
    return ExpansionTile(
      key: PageStorageKey('water-journal-$id'),
      expansionAnimationStyle: AnimationStyle(duration: duration),
      onExpansionChanged: (expanded) async {
        if (!expanded) return;
        // Wait for the full height so the history action clears the bottom bar.
        await WidgetsBinding.instance.endOfFrame;
        if (duration != Duration.zero) {
          await Future<void>.delayed(duration);
          await WidgetsBinding.instance.endOfFrame;
        }
        if (!context.mounted) return;
        final scroll = Scrollable.maybeOf(context);
        if (scroll == null || scroll.position.isScrollingNotifier.value) return;
        await Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: duration,
          curve: Curves.easeOut,
        );
      },
      tilePadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      dense: true,
      title: Text(
        s.waterJournal,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
      children: [
        StatGrid(
          key: ValueKey('water-stats-$id'),
          items: [
            StatItem(s.statsBrews, number.format(use.count)),
            StatItem(
              s.methodAverage,
              use.rating == null ? '—' : number.format(use.rating),
              caption: s.statsRatedCount(use.rated),
            ),
            StatItem(
              s.lastUsed,
              DateFormat.MMMd(s.localeName)
                  .format(DateTime.fromMillisecondsSinceEpoch(use.lastMs)),
            ),
          ],
        ),
        if (onShowBrews != null)
          TextButton.icon(
            key: ValueKey('water-brews-$id'),
            onPressed: onShowBrews,
            icon: const Icon(Icons.history_rounded),
            label: Text(s.navHistory),
          ),
      ],
    );
  }
}

class _WaterSummary extends StatelessWidget {
  const _WaterSummary({required this.profile});
  final WaterProfile profile;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final colors = Theme.of(context).colorScheme;
    final small = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: colors.onSurfaceVariant);
    final number = NumberFormat('0.##', regionalLocale.toString());
    final water = compositionOf(profile);
    final ions = water.ions;
    final precise = NumberFormat('0.###', regionalLocale.toString());
    final hasMinerals = ions.values.any((value) => value != null);
    final added = addedPotassiumOf(profile);
    final metrics = [
      if (water.gh case final value?)
        _HeadlineValue(
          label: 'GH',
          value: number.format(value),
          semantics: s.waterHardness,
        ),
      if (water.kh case final value?)
        _HeadlineValue(
          label: 'KH',
          value: number.format(value),
          semantics: s.waterAlkalinity,
        ),
      if (profile.tdsPpm case final value?)
        _HeadlineValue(
          label: s.waterSummaryTds,
          value: number.format(value),
          semantics: s.waterTdsPpm,
        ),
      if (profile.ph case final value?)
        _HeadlineValue(
          label: s.waterSummaryPh,
          value: number.format(value),
          semantics: s.waterPh,
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1);
        final twoColumns = width >= 230;
        final columns = width >= 290 && metrics.length == 3
            ? 3
            : twoColumns
            ? 2
            : 1;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (metrics.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final item in metrics)
                    SizedBox(
                      width:
                          (constraints.maxWidth - 6 * (columns - 1)) / columns,
                      child: item,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              if (water.gh != null || water.kh != null)
                Text('GH / KH · ${s.waterSummaryUnits}', style: small),
            ],
            if (hasMinerals || added != null) ...[
              const SizedBox(height: 8),
              ExpansionTile(
                key: PageStorageKey('water-composition-${profile.id}'),
                tilePadding: EdgeInsets.zero,
                childrenPadding: const EdgeInsets.only(bottom: 8),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(s.waterCompositionSummary, style: small),
                children: [
                  if (water.conflictingGh) Text(s.waterConflictHint),
                  if (hasMinerals) ...[
                    _ValueColumns(
                      twoColumns: twoColumns,
                      children: [
                        for (final ion in WaterIon.values)
                          _MineralValue(
                            key: ValueKey('water-ion-${ion.name}'),
                            label: ionSymbol(ion),
                            value: ions[ion] == null
                                ? '—'
                                : (ions[ion]! > 0 && ions[ion]! < .1
                                          ? precise
                                          : number)
                                      .format(ions[ion]),
                            semantics:
                                '${ionLabel(s, ion)}: ${ions[ion] == null ? s.waterUnknown : (ions[ion]! > 0 && ions[ion]! < .1 ? precise : number).format(ions[ion])}',
                          ),
                      ],
                    ),
                    if (ions.values.any((value) => value == null))
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(s.waterSummaryMissing, style: small),
                      ),
                  ],
                  if (added != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      s.waterPotassiumAdded(number.format(added)),
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                    ),
                    Text(s.waterPotassiumTotalUnknown, style: small),
                  ],
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _ValueColumns extends StatelessWidget {
  const _ValueColumns({required this.children, required this.twoColumns});
  final List<Widget> children;
  final bool twoColumns;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (var index = 0; index < children.length; index += twoColumns ? 2 : 1)
        Padding(
          padding: EdgeInsets.only(top: index == 0 ? 0 : 8),
          child: twoColumns && index + 1 < children.length
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: children[index]),
                    const SizedBox(width: 16),
                    Expanded(child: children[index + 1]),
                  ],
                )
              : children[index],
        ),
    ],
  );
}

class _HeadlineValue extends StatelessWidget {
  const _HeadlineValue({
    required this.label,
    required this.value,
    required this.semantics,
  });
  final String label;
  final String value;
  final String semantics;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: '$semantics: $value',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.primaryContainer.withValues(alpha: .45),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              Text(
                value,
                style: theme.textTheme.titleLarge?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MineralValue extends StatelessWidget {
  const _MineralValue({
    super.key,
    required this.label,
    required this.value,
    this.semantics,
  });
  final String label;
  final String value;
  final String? semantics;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: semantics,
      excludeSemantics: semantics != null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Flexible(
              child: Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

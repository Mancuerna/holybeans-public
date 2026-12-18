import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/domain/water_sensory.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/equipment/water_chart.dart';
import 'package:holybeans/ui/equipment/water_choices.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';

class WaterComparisonPage extends StatefulWidget {
  const WaterComparisonPage({
    super.key,
    required this.profiles,
    this.initial,
    this.references = const [],
  });
  final List<WaterProfile> profiles;
  final WaterProfile? initial;
  final List<WaterPreset> references;

  @override
  State<WaterComparisonPage> createState() => _WaterComparisonPageState();
}

class _WaterComparisonPageState extends State<WaterComparisonPage> {
  late Object first =
      widget.initial ??
      widget.profiles.firstOrNull ??
      widget.references.firstOrNull ??
      WaterPreset.baristaHustle;
  late Object second =
      widget.references.where((p) => p != first).firstOrNull ??
      widget.profiles
          .where(
            (p) =>
                p != first &&
                !compositionOf(p).conflictingGh &&
                p.ghPpmAsCaCO3 != null &&
                p.khPpmAsCaCO3 != null,
          )
          .firstOrNull ??
      (first == WaterPreset.baristaHustle
          ? WaterPreset.raoPerger
          : WaterPreset.baristaHustle);

  Future<void> _pick(bool isFirst) async {
    final selection = await pickWater(context, widget.profiles);
    if (!mounted || selection == null) return;
    if (selection == (isFirst ? second : first)) {
      _swap();
    } else {
      setState(() {
        if (isFirst) {
          first = selection;
        } else {
          second = selection;
        }
      });
    }
  }

  void _swap() => setState(() {
    final previous = first;
    first = second;
    second = previous;
  });

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    WaterChartPoint point(Object value, String id) {
      final profile = value is WaterProfile ? value : null;
      return WaterChartPoint(
        id: id,
        label: profile?.name ?? presetLabel(s, value as WaterPreset),
        water: profile != null
            ? compositionOf(profile)
            : (value as WaterPreset).composition,
        kind: id == 'A' ? WaterPointKind.profile : WaterPointKind.reference,
      );
    }

    final a = point(first, 'A');
    final b = point(second, 'B');
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.waterCompareTitle),
        actions: [
          IconButton(
            key: const ValueKey('water-swap'),
            tooltip: s.waterSwap,
            onPressed: _swap,
            icon: const Icon(Icons.swap_vert),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            for (final p in [a, b])
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  key: ValueKey('water-compare-${p.id}'),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  leading: CircleAvatar(
                    radius: 17,
                    backgroundColor: p == a
                        ? theme.colorScheme.primary
                        : theme.colorScheme.tertiary,
                    foregroundColor: p == a
                        ? theme.colorScheme.onPrimary
                        : theme.colorScheme.onTertiary,
                    child: Text(p.id),
                  ),
                  title: Text(p.label),
                  subtitle: Text(
                    [
                      waterSummary(p.water),
                      if (p.water.conflictingGh) s.waterConflict,
                    ].join(' · '),
                  ),
                  trailing: const Icon(Icons.search),
                  onTap: () => _pick(p == a),
                ),
              ),
            SensoryBars(first: a.water, second: b.water),
            const SizedBox(height: 16),
            Text(s.waterDelta, style: theme.textTheme.titleMedium),
            const SizedBox(height: 6),
            Text(s.waterCompositionUnits, style: theme.textTheme.bodySmall),
            _DifferenceTable(a.water, b.water),
            if (a.hasCoordinates && b.hasCoordinates) ...[
              const SizedBox(height: 20),
              WaterChart(points: [a, b]),
            ],
          ],
        ),
      ),
    );
  }
}

class _DifferenceTable extends StatelessWidget {
  const _DifferenceTable(this.first, this.second);
  final WaterComposition first;
  final WaterComposition second;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    String number(double? n) => n == null ? '—' : fieldNumber(n);
    TableRow row(String label, double? a, double? b, {bool header = false}) {
      final delta = a == null || b == null ? null : b - a;
      final difference = delta == null
          ? '—'
          : delta.abs() < .0005
          ? '0'
          : '${delta > 0 ? '+' : ''}${number(delta)}';
      final cells = header
          ? [label, 'A', 'B', 'B − A']
          : [label, number(a), number(b), difference];
      return TableRow(
        children: [
          for (var i = 0; i < cells.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 3),
              child: Text(
                cells[i],
                textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                style: header || i == 3
                    ? theme.textTheme.titleSmall
                    : theme.textTheme.bodyMedium,
              ),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final minWidth = MediaQuery.textScalerOf(context).scale(296);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: constraints.maxWidth.clamp(minWidth, double.infinity),
            child: Table(
              border: TableBorder(
                horizontalInside: BorderSide(
                  color: theme.colorScheme.outlineVariant,
                ),
              ),
              children: [
                row('', null, null, header: true),
                row('GH', first.gh, second.gh),
                row('KH', first.kh, second.kh),
                for (final ion in WaterIon.values)
                  row(ionSymbol(ion), first[ion], second[ion]),
              ],
            ),
          ),
        );
      },
    );
  }
}

class SensoryBars extends StatelessWidget {
  const SensoryBars({super.key, required this.first, this.second});
  final WaterComposition first;
  final WaterComposition? second;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final s = AppLocalizations.of(context);
    final a = WaterSensory.estimate(first);
    final b = second == null ? null : WaterSensory.estimate(second!);
    Widget bar(String id, int? level, Color color) {
      return Expanded(
        child: Row(
          children: [
            if (second != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: Text(
                  id,
                  style: theme.textTheme.labelMedium?.copyWith(color: color),
                ),
              ),
            if (level == null)
              const Text('—')
            else
              Expanded(
                child: Semantics(
                  value: '$level / 5',
                  child: Row(
                    children: [
                      for (var i = 0; i < 5; i++)
                        Expanded(
                          child: Container(
                            height: 9,
                            margin: const EdgeInsetsDirectional.only(end: 3),
                            decoration: BoxDecoration(
                              color: i < level
                                  ? color
                                  : colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget metric(String name, int? av, int? bv) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(name, style: theme.textTheme.labelLarge),
          const SizedBox(height: 4),
          Row(
            children: [
              bar('A', av, colors.primary),
              if (second != null) ...[
                const SizedBox(width: 16),
                bar('B', bv, colors.tertiary),
              ],
            ],
          ),
        ],
      ),
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 12, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.waterSensory,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: s.waterSensoryHelp,
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      scrollable: true,
                      title: Text(s.waterSensoryHelp),
                      content: Text(s.waterSensoryMethod),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(context),
                          child: Text(
                            MaterialLocalizations.of(context).closeButtonLabel,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            if (a != null || b != null) ...[
              metric(s.waterSensoryClarity, a?.clarity, b?.clarity),
              metric(s.waterSensoryBody, a?.body, b?.body),
              metric(s.waterSensoryAcidity, a?.acidity, b?.acidity),
              Text(s.waterSensoryNote, style: theme.textTheme.bodySmall),
            ],
            if (a == null || (second != null && b == null))
              Text(s.waterSensoryMissing, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

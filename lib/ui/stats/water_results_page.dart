import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/water_results.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/stats/stats_data.dart';
import 'package:intl/intl.dart';

enum _View { matched, method, overall }

/// Compares journal ratings in the same period as the parent Brews tab.
class WaterResultsPage extends StatefulWidget {
  const WaterResultsPage({super.key, required this.data});
  final StatsData data;

  @override
  State<WaterResultsPage> createState() => _WaterResultsPageState();
}

class _WaterResultsPageState extends State<WaterResultsPage> {
  late final coffees = {
    for (final coffee in widget.data.coffees) coffee.id: coffee,
  };
  late final results = widget.data.waters;
  late _View view = results.matched.isNotEmpty
      ? _View.matched
      : results.byMethod.isNotEmpty
      ? _View.method
      : _View.overall;
  String search = '';

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final range = switch (widget.data.range) {
      StatsRange.week => s.statsRangeWeek,
      StatsRange.month => s.statsRangeMonth,
      StatsRange.quarter => s.statsRangeQuarter,
      StatsRange.year => s.statsRangeYear,
      StatsRange.thisYear => s.statsRangeThisYear,
      StatsRange.all => s.statsRangeAll,
    };
    final (groups, hint) = switch (view) {
      _View.matched => (results.matched, s.statsWaterPairedHint),
      _View.method => (results.byMethod, s.statsWaterMethodHint),
      _View.overall => ([results.overall], s.statsWaterAllHint),
    };
    final visible = search.isEmpty
        ? groups
        : groups.where((group) {
            final coffee = coffees[group.coffeeId];
            return foldSuggestion(
              '${coffee?.name ?? ''} ${coffee?.roaster ?? ''} ${group.method ?? ''}',
            ).contains(search);
          }).toList();
    final number = NumberFormat('0.##', regionalLocale.toString());
    return Scaffold(
      appBar: AppBar(title: Text(s.statsWaterResults)),
      body: SafeArea(
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '$range · ${s.statsWaterCount(results.overall.scores.length)} · ${s.brewsCount(results.count)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final option in _View.values)
                          ChoiceChip(
                            key: ValueKey('water-view-${option.name}'),
                            selected: view == option,
                            showCheckmark: false,
                            label: Text(switch (option) {
                              _View.matched => s.statsWaterCoffee,
                              _View.method => s.statsWaterMethod,
                              _View.overall => s.statsWaterOverall,
                            }),
                            onSelected: (_) {
                              if (view == option) return;
                              setState(() {
                                view = option;
                                search = '';
                              });
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(hint),
                    if (groups.length > 4)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: TextField(
                          key: ValueKey('water-results-search-${view.name}'),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(Icons.search),
                            hintText: s.statsWaterSearch,
                          ),
                          onChanged: (text) => setState(
                            () => search = foldSuggestion(text.trim()),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (visible.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Text(
                    search.isNotEmpty
                        ? s.waterNoMatches
                        : view == _View.matched
                        ? s.statsWaterFew
                        : s.statsWaterFewMethods,
                  ),
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverList.builder(
                itemCount: visible.length,
                itemBuilder: (context, index) {
                  final group = visible[index];
                  final coffee = coffees[group.coffeeId];
                  return Card(
                    margin: const EdgeInsets.only(bottom: 12),
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            coffee?.name ??
                                group.method ??
                                s.statsAverageRatingShort,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (coffee != null)
                            Text(
                              [
                                if (coffee.roaster.trim().isNotEmpty)
                                  coffee.roaster,
                                ?group.method,
                              ].join(' · '),
                              style: theme.textTheme.bodySmall,
                            ),
                          for (final score in group.scores)
                            _ScoreRow(score: score, number: number),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                child: Text(
                  '${s.statsWaterCaution} ${s.statsIncludesArchived}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScoreRow extends StatelessWidget {
  const _ScoreRow({required this.score, required this.number});
  final WaterScore score;
  final NumberFormat number;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final average = score.average;
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          OverflowBar(
            alignment: MainAxisAlignment.spaceBetween,
            spacing: 10,
            children: [
              Text(
                score.name.isEmpty ? s.waterProfile : score.name,
                style: theme.textTheme.bodyLarge,
              ),
              Text(
                average == null ? '—' : '${number.format(average)} / 10',
                style: theme.textTheme.titleMedium,
              ),
            ],
          ),
          if (average != null) ...[
            const SizedBox(height: 6),
            ExcludeSemantics(
              child: LinearProgressIndicator(
                value: (average / 10).clamp(0, 1),
                minHeight: 6,
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ],
          const SizedBox(height: 5),
          Text(
            '${s.brewsCount(score.brews)} · ${s.statsRatedCount(score.rated)}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

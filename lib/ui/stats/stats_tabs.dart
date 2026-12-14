import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/domain/brew_stats.dart';
import 'package:holybeans/domain/stats_comparison.dart';
import 'package:holybeans/domain/stats_insights.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/stats/stats_charts.dart';
import 'package:holybeans/ui/stats/stats_consumption.dart';
import 'package:holybeans/ui/stats/stats_data.dart';
import 'package:holybeans/ui/stats/stats_widgets.dart';
import 'package:intl/intl.dart';

/// Cups, coffee used, rating and what is left, the cups over time and the
/// daily activity.
class StatsOverviewTab extends StatelessWidget {
  const StatsOverviewTab({super.key, required this.data, this.onCaffeine});

  final VoidCallback? onCaffeine;

  final StatsData data;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final stats = data.stats;
    final number = NumberFormat('0.#', regionalLocale.toString());
    final comparison = data.range == StatsRange.thisYear
        ? s.statsChangeVsLastYear
        : s.statsChangeVsPrevious;
    final hasBrews = stats.count > 0;
    final perPeriod = data.perPeriod;
    final periodName = data.period.name;
    return StatsTabList(
      key: const ValueKey('stats-list'),
      includeArchiveNote: false,
      children: [
        Card(
          key: const ValueKey('stats-overview'),
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.statsBrews, style: muted),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${stats.count}',
                              key: const ValueKey('stats-brew-count'),
                              style: AppTheme.figures(
                                theme.textTheme.displaySmall,
                              ),
                            ),
                          ),
                          if (_change(
                                comparison,
                                stats.count,
                                data.previous?.count,
                              )
                              case final change?)
                            Text(change, style: muted),
                        ],
                      ),
                    ),
                    if (stats.brewsPerDay case final perDay? when hasBrews)
                      Flexible(
                        flex: 2,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.statsBrewsPerDay, style: muted),
                            Text(
                              formatDecimal(
                                perDay,
                                pattern: '0.0#',
                                locale: regionalLocale.toString(),
                              ),
                              style: AppTheme.figures(
                                theme.textTheme.headlineSmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (hasBrews) ...[
                  const SizedBox(height: 16),
                  StatsBarChart(
                    showLatest: true,
                    key: const ValueKey('stats-brews-per-period'),
                    summary: s.statsBrewsPerPeriod(periodName),
                    bars: [
                      for (final total in perPeriod)
                        (
                          label:
                              data.period == StatsPeriod.month &&
                                  perPeriod.length > 12
                              ? DateFormat(
                                  'MMM yy',
                                  regionalLocale.toString(),
                                ).format(total.start)
                              : statsPeriodLabel(s, total.start, data.period),
                          value: total.value,
                          readout:
                              '${statsPeriodLabel(s, total.start, data.period, long: true)} · ${number.format(total.value)}',
                        ),
                    ],
                  ),

                  if (stats.doseCount > 0 || stats.averageRating != null)
                    const Divider(height: 22),
                ],
                StatGrid(
                  maxColumns: 2,
                  grouped: true,
                  items: [
                    if (stats.doseCount > 0)
                      StatItem(
                        s.statsGround,
                        formatGrams(
                          stats.groundGrams,
                          regionalLocale.toString(),
                        ),
                        caption: _change(
                          comparison,
                          stats.groundGrams,
                          data.previous?.groundGrams,
                        ),
                      ),
                    if (stats.averageDose case final dose?)
                      StatItem(
                        s.statsAverageDose,
                        formatGrams(dose, regionalLocale.toString()),
                        caption: _change(
                          comparison,
                          dose,
                          data.previous?.averageDose,
                        ),
                      ),
                    if (stats.averageRating case final rating?)
                      StatItem(
                        s.statsAverageRatingShort,
                        '${number.format(rating)} / 10',
                      ),
                    if (stats.averageRating != null)
                      StatItem(s.statsRatedLabel, '${stats.ratedCount}'),
                  ],
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(s.statsIncludesArchived, style: muted),
        ),
        Card(
          key: const ValueKey('stats-inventory-note'),
          margin: EdgeInsets.zero,
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.inventory_2_outlined, size: 20),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        s.statsTotalStock,
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                    Flexible(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            formatGrams(
                              data.remainingGrams + data.frozenGrams,
                              regionalLocale.toString(),
                            ),
                            style: AppTheme.figures(theme.textTheme.titleLarge),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (data.frozenGrams > 0)
                  Text(
                    s.statsFrozenPart(
                      formatGrams(data.frozenGrams, regionalLocale.toString()),
                    ),
                  ),
                const SizedBox(height: 4),
                Text(s.statsCurrentInventoryNote, style: muted),
              ],
            ),
          ),
        ),
        if (!hasBrews)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              s.statsNoBrewsInRange,
              key: const ValueKey('stats-empty'),
              style: theme.textTheme.bodyLarge,
            ),
          ),
        if (onCaffeine != null)
          ListTile(
            key: const ValueKey('stats-caffeine'),
            leading: const Icon(Icons.insights_outlined),
            title: Text(s.caffeineHistory),
            trailing: const Icon(Icons.chevron_right),
            onTap: onCaffeine,
          ),
        if (hasBrews) StatsConsumption(data: data),
        StatsSection(
          title: s.statsActivity,
          subtitle: s.statsActivityHint,
          child: ActivityCalendar(
            brews: data.allBrews,
            today: data.now,
            preparedCounts: data.activity,
          ),
        ),
      ],
    );
  }
}

/// How many coffees, roasters and origins, how long after roasting they
/// were first brewed, and the favourite origins, processes, varieties,
/// roasters and best-rated coffees.
class StatsBeansTab extends StatelessWidget {
  const StatsBeansTab({
    super.key,
    required this.data,
    required this.count,
    required this.onCountChanged,
  });

  final StatsCount count;
  final ValueChanged<StatsCount> onCountChanged;

  final StatsData data;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final stats = data.stats;
    final firstCup = data.firstCup;
    final rankings = stats.rankings[count]!;
    return StatsTabList(
      key: const ValueKey('stats-list-beans'),
      children: [
        StatGrid(
          key: const ValueKey('stats-beans-overview'),
          items: [
            StatItem(s.statsBeansTried, '${stats.beansTried}'),
            StatItem(s.statsRoastersTried, '${stats.roastersTried}'),
            StatItem(s.statsOriginsTried, '${stats.originsTried}'),
            if (firstCup != null)
              StatItem(
                s.statsFirstCup,
                s.statsDaysAfterRoast(firstCup.round()),
                caption: s.statsDaysAfterRoastCaption,
              ),
          ],
        ),
        if (stats.count == 0)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(s.statsNoBrewsInRange),
          ),
        if (stats.count > 0)
          StatsSection(
            title: s.statsCountBy,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final mode in StatsCount.values)
                  ChoiceChip(
                    key: ValueKey('stats-count-${mode.name}'),
                    label: Text(switch (mode) {
                      StatsCount.brews => s.statsBrews,
                      StatsCount.bags => s.coffeeBags,
                      StatsCount.coffees => s.statsBeansTried,
                    }),
                    labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                    showCheckmark: false,
                    selected: count == mode,
                    onSelected: (_) => onCountChanged(mode),
                  ),
              ],
            ),
          ),
        if (stats.count > 0 && count == StatsCount.bags)
          Text(s.statsBagsHint, style: Theme.of(context).textTheme.bodySmall),
        for (final (title, key, items) in [
          (s.statsTopOrigins, 'origins', rankings.origins),
          (s.statsTopProcesses, 'processes', rankings.processes),
          (s.statsTopVarieties, 'varieties', rankings.varieties),
          (s.statsTopRoasters, 'roasters', rankings.roasters),
        ])
          if (items.isNotEmpty)
            StatsSection(
              title: title,
              child: RankedBars(
                title: title,
                keyPrefix: key,
                items: items,
                count: count,
              ),
            ),
        if (stats.topRatedBeans.isNotEmpty)
          StatsSection(
            title: s.statsTopRatedBeans,
            subtitle: s.statsTopRatedHint,
            child: RankedBars(
              title: s.statsTopRatedBeans,
              keyPrefix: 'top-rated',
              items: stats.topRatedBeans,
              byRating: true,
            ),
          ),
      ],
    );
  }
}

/// "+18 % vs previous period", or null when there is nothing to compare.
/// Changes under half a percent read as the same figure and are left out.
String? _change(String Function(String) format, num current, num? previous) {
  final change = relativeChange(current, previous);
  if (change == null || change.abs() < .005) return null;
  final percent = NumberFormat.percentPattern(regionalLocale.toString())
      .format(change.abs());
  return format('${change > 0 ? '+' : '−'}$percent');
}

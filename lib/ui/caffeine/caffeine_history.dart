import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

Future<void> openCaffeineHistory(
  BuildContext context,
  JournalQueries queries, {
  DateTime? now,
}) => Navigator.push(
  context,
  MaterialPageRoute<void>(
    builder: (context) => Scaffold(
      appBar: AppBar(title: Text(AppLocalizations.of(context).caffeineHistory)),
      body: CaffeineView(
        queries: queries,
        history: true,
        now: now,
        builder: (context, log, failed) =>
            log == null ? CaffeineLoading(failed) : _History(log),
      ),
    ),
  ),
);

class _History extends StatelessWidget {
  const _History(this.log);
  final CaffeineLog log;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final days = log.days.values.where((d) => d.drinks.isNotEmpty).toList()
      ..sort((a, b) => b.date.compareTo(a.date));
    final month = log.recent(30);
    final peak = month.fold<double>(1, (n, d) => math.max(n, d.total.mg));
    String average(int count) {
      final mg = log.average(count);
      if (mg == 0 && log.recent(count).any((day) => day.missing > 0)) {
        return '—';
      }
      return caffeineMg(mg);
    }

    final last = log.usualLastMinute;
    final theme = Theme.of(context);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      itemCount: days.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(s.caffeineDaily, style: theme.textTheme.titleLarge),
                      StatGrid(
                        maxColumns: 2,
                        items: [
                          StatItem(s.statsRangeWeek, average(7)),
                          StatItem(s.statsRangeMonth, average(30)),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 88,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final day in month)
                              Expanded(
                                child: Tooltip(
                                  message:
                                      '${formatRegionalDate(day.date, regionalLocale)} · ${dailyMg(day)}',
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 1,
                                    ),
                                    child: Align(
                                      alignment: Alignment.bottomCenter,
                                      child: Container(
                                        height: math.max(
                                          2,
                                          88 * day.total.mg / peak,
                                        ),
                                        decoration: BoxDecoration(
                                          borderRadius: BorderRadius.circular(
                                            4,
                                          ),
                                          color: day.total.mg == 0
                                              ? theme.colorScheme.outlineVariant
                                              : day == log.today
                                              ? theme.colorScheme.primary
                                              : theme.colorScheme.secondary,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          Text(
                            formatRegionalDate(
                              month.first.date,
                              regionalLocale,
                            ),
                          ),
                          Text(s.today),
                        ],
                      ),
                      const SizedBox(height: 14),
                      if (last != null)
                        Text(
                          '${s.caffeineLast} · ${formatRegionalTime(DateTime(2000, 1, 1, last ~/ 60, last % 60), regionalLocale)}',
                          style: theme.textTheme.titleMedium,
                        ),
                      Text(
                        s.caffeineAverageHint,
                        style: theme.textTheme.bodySmall,
                      ),
                      if (month.any((d) => d.missing > 0))
                        Text(s.caffeinePartial),
                    ],
                  ),
                ),
              ),
              if (days.isEmpty) Text(s.noBrews),
            ],
          );
        }
        final day = days[index - 1];
        return ExpansionTile(
          key: PageStorageKey(day.date),
          title: Text(formatRegionalDate(day.date, regionalLocale)),
          subtitle: Text(
            [dailyMg(day), if (day.missing > 0) s.caffeinePartial].join(' · '),
          ),
          children: [for (final drink in day.drinks) CaffeineDrinkTile(drink)],
        );
      },
    );
  }
}

class CaffeineDrinkTile extends StatelessWidget {
  const CaffeineDrinkTile(this.drink, {super.key});
  final CaffeineDrink drink;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return ListTile(
      title: Text(
        '${formatRegionalTime(drink.at, regionalLocale)} · ${drink.coffee}',
      ),
      subtitle: Text(
        [
          drink.method,
          if (drink.dose case final grams?)
            formatGrams(grams, regionalLocale.toString()),
          if (drink.percent != 100) '${drink.percent}%',
          if (drink.percent == 0)
            s.caffeineNone
          else if (drink.amount case final amount?)
            caffeineMg(amount.mg)
          else
            s.caffeineMissing,
        ].join(' · '),
      ),
    );
  }
}

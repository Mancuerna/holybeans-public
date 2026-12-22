import 'package:flutter/material.dart';
import 'package:holybeans/domain/calendar_days.dart';
import 'package:holybeans/domain/stock_forecast.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/core/semantic_colors.dart';
import 'package:holybeans/ui/home/stock_projection.dart';
import 'package:holybeans/ui/stats/stats_charts.dart';
import 'package:intl/intl.dart';

/// Snapshot of the stock shown on Home and the complete days before opening.
class StockForecastPage extends StatefulWidget {
  const StockForecastPage({
    super.key,
    required this.now,
    required this.available,
    required this.frozen,
    required this.incomplete,
    required this.load,
  });

  final DateTime now;
  final double available;
  final double frozen;
  final bool incomplete;
  final Future<List<ConsumptionDay>> Function() load;

  @override
  State<StockForecastPage> createState() => _StockForecastPageState();
}

class _StockForecastPageState extends State<StockForecastPage> {
  late Future<List<ConsumptionDay>> history = widget.load();
  int period = 30;
  bool includeFrozen = false;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.forecastTitle)),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: FutureBuilder(
            future: history,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return Center(
                  child: TextButton.icon(
                    onPressed: () => setState(() => history = widget.load()),
                    icon: const Icon(Icons.refresh),
                    label: Text('${s.dataError} · ${s.retry}'),
                  ),
                );
              }
              if (!snapshot.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final forecast = StockForecast(
                snapshot.requireData,
                period,
                widget.available + (includeFrozen ? widget.frozen : 0),
              );
              return _content(forecast);
            },
          ),
        ),
      ),
    );
  }

  Widget _content(StockForecast forecast) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final region = regionalLocale;
    final shortDate = DateFormat.Md(region.toString());
    String grams(double value) => formatGrams(value, region.toString());
    final today = calendarDay(widget.now);
    final daily = forecast.daily;
    final end = forecast.endDay;
    final days = forecast.days;
    final average = daily <= 0
        ? '—'
        : s.forecastPerDay(daily < 0.05 ? '< ${grams(0.1)}' : grams(daily));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      children: [
        _Panel([
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(s.forecastDaily, style: theme.textTheme.labelLarge),
                  Text(
                    average,
                    style: AppTheme.figures(theme.textTheme.titleLarge),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in [7, 30])
                    ChoiceChip(
                      key: ValueKey('forecast-period-$n'),
                      label: Text(s.daysCount(n)),
                      selected: period == n,
                      onSelected: (_) => setState(() => period = n),
                    ),
                ],
              ),
            ],
          ),
          if (widget.frozen > 0)
            SwitchListTile(
              key: const ValueKey('forecast-frozen'),
              contentPadding: EdgeInsets.zero,
              title: Text(s.forecastFrozen),
              subtitle: Text(
                '+ ${grams(widget.frozen)}',
                style: TextStyle(color: frozenColor(context)),
              ),
              value: includeFrozen,
              onChanged: (value) => setState(() => includeFrozen = value),
            ),
          if (widget.incomplete) Text(s.forecastMissingStock),
          if (forecast.missing > 0)
            Text(s.forecastMissingDose(forecast.missing)),
        ]),
        _Panel([
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (end != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      forecast.stock < daily
                          ? s.forecastUnderDay
                          : '≈ ${s.daysCount(end)}',
                      style: AppTheme.figures(theme.textTheme.headlineSmall)
                          .copyWith(color: theme.colorScheme.primary),
                    ),
                    Text(
                      s.forecastUntil(
                        formatRegionalDate(
                          today.add(Duration(days: end)),
                          region,
                        ),
                      ),
                    ),
                  ],
                ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    includeFrozen ? s.statsTotalStock : s.availableFresh,
                    style: theme.textTheme.labelLarge,
                  ),
                  Text(
                    grams(forecast.stock),
                    style: AppTheme.figures(theme.textTheme.titleLarge),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (end != null)
            StockProjection(
              key: ValueKey((period, includeFrozen)),
              today: today,
              forecast: forecast,
              end: end,
            )
          else
            Text(
              forecast.stock <= 0
                  ? s.forecastEmpty
                  : daily <= 0
                  ? s.forecastNoHistory
                  : s.forecastOutOfRange,
            ),
        ]),
        if (days.isNotEmpty)
          _Panel([
            Text(s.forecastHistory, style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            StatsBarChart(
              key: const ValueKey('forecast-consumption'),
              showLatest: true,
              height: 92,
              summary: '${grams(forecast.total)} · ${s.daysCount(days.length)}',
              bars: [
                for (final day in days)
                  (
                    label: shortDate.format(day.date),
                    value: day.grams,
                    readout:
                        '${formatRegionalDate(day.date, region)} · ${grams(day.grams)}',
                  ),
              ],
            ),
          ]),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(s.forecastHint, style: theme.textTheme.bodySmall),
        ),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel(this.children);
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

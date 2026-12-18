import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/stats_insights.dart';
import 'package:holybeans/data/repositories/water_results.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/domain/grinder_consumption.dart';
import 'package:holybeans/domain/stats_comparison.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:intl/intl.dart';

/// What every stats tab reads: the period's figures and the journal they
/// come from.
class StatsData {
  StatsData({
    required this.stats,
    required this.range,
    required this.now,
    required this.allBrews,
    required this.coffees,
    required this.lots,
    required this.pricePerKg,
    required this.styleOf,
    required this.remainingGrams,
    required this.frozenGrams,
    this.previous,
  });

  final BrewStats stats;

  /// The same figures for the comparison period. Null for all time.
  final BrewStats? previous;
  final StatsRange range;
  final DateTime now;

  /// Every brew, whatever the period: streaks and the order of each
  /// coffee's brews need them.
  final List<Brew> allBrews;
  final List<Coffee> coffees;
  final List<CoffeeLot> lots;
  final Map<String, double> pricePerKg;
  final BrewStyle Function(Brew brew) styleOf;
  final double remainingGrams;
  final double frozenGrams;

  late final _rangeIds = {for (final brew in stats.brews) brew.id};
  late final _rangeBrews = [
    for (final brew in allBrews)
      if (_rangeIds.contains(brew.id)) brew,
  ];

  late final perPeriod = totalsPerPeriod(
    [
      for (final brew in _rangeBrews)
        (DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs), 1.0),
    ],
    period,
    now: now,
    from: from,
  );
  late final activity = brewsPerDay(allBrews);
  late final streaks = (
    current: currentStreak(activity, now),
    longest: longestStreak(activity),
  );
  late final firstCup = medianDaysToFirstBrew(allBrews, _rangeBrews, lots);
  late final averages = styleAverages(_rangeBrews, styleOf);
  late final espressoHistogram = histogram([
    for (final seconds in averages[BrewStyle.espresso]?.times ?? const <int>[])
      if (seconds <= 120) seconds,
  ], 5);
  late final filterHistogram = histogram([
    for (final seconds in averages[BrewStyle.filter]?.times ?? const <int>[])
      if (seconds <= 1200) seconds,
  ], 30);
  // The user's own reference: where their well-rated shots land.
  late final bestEspressoTimes = espressoHistogram.length < 2
      ? null
      : bestShotTimes([
          for (final brew in _rangeBrews)
            if (styleOf(brew) == BrewStyle.espresso)
              if (brew.timeSeconds case final seconds? when seconds <= 120)
                (seconds: seconds, rating: brew.rating),
        ]);
  late final learning = learningCurve(allBrews, _rangeBrews);
  late final waters = WaterResults.fromBrews(_rangeBrews);
  late final temperatures = ratingByTemperature(_rangeBrews);
  late final _purchaseLots = range == StatsRange.thisYear
      ? lots
            .where((lot) => !statsDay(purchaseDate(lot)).isAfter(statsDay(now)))
            .toList()
      : lots;
  late final bought = purchases(_purchaseLots, pricePerKg, from: from);
  late final values = coffeeValues(_rangeBrews, coffees, pricePerKg);
  late final spent = bought.fold<double>(0, (sum, bag) => sum + bag.price);
  late final averagePurchasePricePerKg = _paidPricePerKg();

  double? _paidPricePerKg() {
    final paid = PaidBags();
    for (final bag in bought) {
      paid.add(bag.price, bag.grams);
    }
    return paid.pricePerKg;
  }

  late final ratedValues = [
    for (final value in values)
      if (value.costPerCup != null && value.averageRating != null) value,
  ];
  late final bestValues = bestValue(values);
  late final costRatingMinimum = ratedValues.isEmpty
      ? null
      : ratedValues.map((value) => value.averageRating!).reduce(math.min);
  late final roasterPrices = pricePerKgByRoaster(
    coffees,
    _purchaseLots,
    pricePerKg,
    from: from,
  );
  late final spending = totalsPerPeriod(
    [for (final bag in bought) (bag.date, bag.price)],
    period,
    now: now,
    from: from,
  );
  late final spendingPeriods = spending
      .where((total) => total.value > 0)
      .length;
  late final consumption = consumptionByGrinder([
    for (final brew in _rangeBrews)
      (
        grinderId: brew.grinderId,
        grinderName: brew.grinderName,
        isPreGround: brew.isPreGround,
        grams: brew.doseGrams,
        brewedAtMs: brew.brewedAtMs,
      ),
  ]);
  late final consumedPeriods = totalsPerPeriod(
    [
      for (final brew in _rangeBrews)
        if (brew.doseGrams case final grams? when grams.isFinite && grams > 0)
          (DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs), grams),
    ],
    period,
    now: now,
    from: from,
  );

  /// Force lazy calculations on the worker before publishing the snapshot.
  List<Object?> prepareInsights() => [
    perPeriod,
    activity,
    streaks,
    firstCup,
    averages,
    espressoHistogram,
    filterHistogram,
    bestEspressoTimes,
    learning,
    temperatures,
    waters,
    bought,
    values,
    spent,
    averagePurchasePricePerKg,
    ratedValues,
    bestValues,
    costRatingMinimum,
    roasterPrices,
    spending,
    spendingPeriods,
    consumption,
    consumedPeriods,
  ];

  StatsPeriod get period => periodFor(range);

  /// The first day of the period; null for all time.
  DateTime? get from => range.start(now);
}

/// Reuse the two regional formatters across all bars in one chart.
class StatsPeriodLabels {
  StatsPeriodLabels(this.strings, this.period, {this.includeYear = false});

  final AppLocalizations strings;
  final StatsPeriod period;
  final bool includeYear;
  final _locale = regionalLocale.toString();
  late final _short = switch (period) {
    StatsPeriod.day => DateFormat.E(_locale),
    StatsPeriod.week => DateFormat.MMMd(_locale),
    StatsPeriod.month =>
      includeYear ? DateFormat('MMM yy', _locale) : DateFormat.MMM(_locale),
  };
  late final _long = switch (period) {
    StatsPeriod.day => DateFormat.MMMEd(_locale),
    StatsPeriod.week => _short,
    StatsPeriod.month => DateFormat.yMMMM(_locale),
  };

  String label(DateTime start) => _short.format(start);
  String readout(DateTime start) {
    final date = _long.format(start);
    return period == StatsPeriod.week ? strings.statsWeekOf(date) : date;
  }
}

/// The tab's sections, scrolling, with room at the end.
class StatsTabList extends StatelessWidget {
  const StatsTabList({
    super.key,
    required this.children,
    this.includeArchiveNote = true,
  });
  final bool includeArchiveNote;

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView.builder(
    itemCount: children.length + (includeArchiveNote ? 1 : 0),
    itemBuilder: (context, index) => index < children.length
        ? children[index]
        : Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              AppLocalizations.of(context).statsIncludesArchived,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
    padding: const EdgeInsets.fromLTRB(20, 4, 20, 40),
  );
}

import 'dart:collection';

import 'package:holybeans/domain/calendar_days.dart';
import 'package:holybeans/domain/coffee_countries.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/domain/stats_inputs.dart';

/// Period the statistics cover, counted in local days ending today.
enum StatsRange {
  week(7),
  month(30),
  quarter(90),
  year(365),
  thisYear(null),
  all(null);

  const StatsRange(this.days);

  final int? days;

  DateTime? start(DateTime now) => switch (this) {
    StatsRange.all => null,
    StatsRange.thisYear => DateTime.utc(now.year),
    _ => statsDay(now).subtract(Duration(days: days! - 1)),
  };
}

/// Local calendar day of [time], as a UTC midnight so days compare exactly.
DateTime statsDay(DateTime time) => calendarDay(time);

/// Purchase cost in euros per kilogram, or null when either amount is
/// unknown or the purchased weight is not positive.
double? pricePerKgFor({
  required int? paidPriceCents,
  required double? initialGrams,
}) {
  if (paidPriceCents == null ||
      paidPriceCents < 0 ||
      initialGrams == null ||
      !initialGrams.isFinite ||
      initialGrams <= 0) {
    return null;
  }
  return paidPriceCents * 10 / initialGrams;
}

/// Weighted purchase price for comparisons. Free bags still count towards
/// consumption and spending coverage, but contribute no weight here.
class PaidBags {
  double _euros = 0;
  double _grams = 0;
  int count = 0;

  void add(double? euros, double? grams) {
    if (euros == null ||
        !euros.isFinite ||
        euros <= 0 ||
        grams == null ||
        !grams.isFinite ||
        grams <= 0) {
      return;
    }
    _euros += euros;
    _grams += grams;
    count++;
  }

  double? get pricePerKg => count == 0 ? null : _euros * 1000 / _grams;
}

/// Price per kilo of each coffee with a known price and purchased weight:
/// what was paid over the grams bought across all its lots, archived ones
/// included, so older brews keep their cost.
Map<String, double> pricePerKgByCoffee(
  List<StatsCoffee> coffees,
  List<StatsLot> lots,
) {
  final bought = <String, double>{};
  final unknown = <String>{};
  for (final lot in lots) {
    final grams = lot.initialGrams;
    if (grams == null || !grams.isFinite || grams < 0) {
      unknown.add(lot.coffeeId);
    } else {
      bought[lot.coffeeId] = (bought[lot.coffeeId] ?? 0) + grams;
    }
  }
  return {
    for (final coffee in coffees)
      if (coffee.paidPriceCents case final cents?
          when cents >= 0 &&
              !unknown.contains(coffee.id) &&
              (bought[coffee.id] ?? 0) > 0)
        coffee.id: cents * 10 / bought[coffee.id]!,
  };
}

/// Coffee averages for summaries, with exact bag and pre-purchase rates for cups.
class BagPrices extends MapView<String, double> {
  BagPrices(super.averages, this.byLot, this.historical, this.paidCents);
  final Map<String, double?> byLot;
  final Map<String, double> historical;
  final Map<String, int?> paidCents;
}

double? sourcePrice(
  Map<String, double> prices,
  String coffeeId,
  String? lotId,
) {
  if (prices is BagPrices) {
    return lotId == null ? prices.historical[coffeeId] : prices.byLot[lotId];
  }
  return prices[coffeeId];
}

/// Cost of [dose] grams of [coffeeId], or null without a dose or price.
double? brewCost(
  String coffeeId,
  double? dose,
  Map<String, double> pricePerKg, {
  String? lotId,
}) {
  final price = sourcePrice(pricePerKg, coffeeId, lotId);
  return dose == null || price == null ? null : dose * price / 1000;
}

/// Brew counts per local day.
Map<DateTime, int> brewsPerDay(Iterable<int> brewedAtTimes) {
  final counts = <DateTime, int>{};
  for (final time in brewedAtTimes) {
    final day = statsDay(DateTime.fromMillisecondsSinceEpoch(time));
    counts.update(day, (count) => count + 1, ifAbsent: () => 1);
  }
  return counts;
}

/// Consecutive days with a brew ending today, or yesterday when today has
/// none yet, so a streak doesn't break before the morning coffee.
int currentStreak(Map<DateTime, int> counts, DateTime today) {
  var day = statsDay(today);
  if (!counts.containsKey(day)) day = day.subtract(const Duration(days: 1));
  var streak = 0;
  while (counts.containsKey(day)) {
    streak++;
    day = day.subtract(const Duration(days: 1));
  }
  return streak;
}

int longestStreak(Map<DateTime, int> counts) {
  final days = counts.keys.toList()..sort();
  var longest = 0;
  var run = 0;
  DateTime? previous;
  for (final day in days) {
    run = previous != null && day.difference(previous).inDays == 1
        ? run + 1
        : 1;
    if (run > longest) longest = run;
    previous = day;
  }
  return longest;
}

enum StatsCount { brews, bags, coffees }

typedef CoffeeRankings = ({
  List<RankedItem> origins,
  List<RankedItem> roasters,
  List<RankedItem> processes,
  List<RankedItem> varieties,
});

/// A count and the average of the rated brews behind it.
class RankedItem {
  const RankedItem(this.label, this.count, {this.averageRating, this.flag});

  final String label;
  final int count;
  final double? averageRating;
  final String? flag;
}

/// Brews and average rating in one extraction compass cell.
class CompassCellStats {
  const CompassCellStats(this.count, this.averageRating);

  final int count;
  final double? averageRating;
}

class BrewStats {
  BrewStats._({
    required this.brews,
    required this.days,
    required this.groundGrams,
    required this.doseCount,
    required this.ratedCount,
    required this.averageRating,
    required this.compass,
    required this.methods,
    required this.rankings,
    required this.beansTried,
    required this.roastersTried,
    required this.originsTried,
    required this.topRatedBeans,
    required this.ratingByStyle,
    required this.coffeeCost,
    required this.costedCount,
  });

  /// Statistics for the brews in [range], ending on [now]'s day. Archived
  /// beans and brews count too: they are still coffee you made.
  factory BrewStats.compute({
    required List<StatsBrew> brews,
    required List<StatsCoffee> coffees,
    required List<StatsComponent> components,
    required StatsRange range,
    required DateTime now,
    required String languageCode,
    Map<String, double> pricePerKg = const {},
  }) {
    final today = statsDay(now);
    final start = range.start(now);
    final inRange = brews.where((brew) {
      if (start == null) return true;
      final day = statsDay(
        DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs),
      );
      return !day.isBefore(start) && !day.isAfter(today);
    }).toList();
    final firstDay = brews.isEmpty
        ? null
        : brews
              .map(
                (brew) => statsDay(
                  DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs),
                ),
              )
              .reduce((a, b) => a.isBefore(b) ? a : b);
    final observedStart = firstDay == null
        ? null
        : start != null && start.isAfter(firstDay)
        ? start
        : firstDay;
    final days = observedStart == null || observedStart.isAfter(today)
        ? 0
        : today.difference(observedStart).inDays + 1;

    final doses = [for (final brew in inRange) ?brew.doseGrams];
    final ratings = [for (final brew in inRange) ?brew.rating];

    final compassBrews = <(int, int), List<double?>>{};
    for (final brew in inRange) {
      final balance = brew.tasteBalance;
      final strength = brew.tasteStrength;
      if (balance == null || strength == null) continue;
      compassBrews.putIfAbsent((balance, strength), () => []).add(brew.rating);
    }

    final coffeeById = {for (final coffee in coffees) coffee.id: coffee};
    final countriesByCoffee = <String, Map<String, (String, String?)>>{};
    // Process and variety of each coffee, by lower-cased name.
    final processesByCoffee = <String, Map<String, String>>{};
    final varietiesByCoffee = <String, Map<String, String>>{};
    for (final component in components) {
      for (final (value, into) in [
        (component.process, processesByCoffee),
        (component.variety, varietiesByCoffee),
      ]) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) continue;
        into.putIfAbsent(component.coffeeId, () => {})[text.toLowerCase()] =
            text;
      }
    }
    for (final component in components) {
      final country = component.country?.trim();
      if (country == null || country.isEmpty) continue;
      final known = coffeeCountryFor(country);
      final key = known?.code ?? foldCountryName(country);
      countriesByCoffee.putIfAbsent(component.coffeeId, () => {})[key] = (
        known?.nameFor(languageCode) ?? country,
        known?.flag,
      );
    }

    final methodCounts = <String, _Tally>{};
    final originCounts = <String, _CoffeeTally>{};
    final roasterCounts = <String, _CoffeeTally>{};
    final beanCounts = <String, _Tally>{};
    final processCounts = <String, _CoffeeTally>{};
    final varietyCounts = <String, _CoffeeTally>{};
    final styleCounts = <BrewStyle, _Tally>{};
    for (final brew in inRange) {
      methodCounts
          .putIfAbsent(brew.methodName, () => _Tally(brew.methodName))
          .add(brew.rating);
      final coffee = coffeeById[brew.coffeeId];
      if (coffee != null) {
        final roaster = coffee.roaster.trim();
        if (roaster.isNotEmpty) {
          roasterCounts
              .putIfAbsent(roaster.toLowerCase(), () => _CoffeeTally(roaster))
              .record(brew);
        }
        beanCounts
            .putIfAbsent(coffee.id, () => _Tally(coffee.name))
            .add(brew.rating);
      }
      for (final MapEntry(:key, value: (name, flag))
          in (countriesByCoffee[brew.coffeeId] ?? const {}).entries) {
        originCounts
            .putIfAbsent(key, () => _CoffeeTally(name, flag: flag))
            .record(brew);
      }
      for (final (byCoffee, counts) in [
        (processesByCoffee, processCounts),
        (varietiesByCoffee, varietyCounts),
      ]) {
        for (final MapEntry(:key, value: name)
            in (byCoffee[brew.coffeeId] ?? const {}).entries) {
          counts.putIfAbsent(key, () => _CoffeeTally(name)).record(brew);
        }
      }
      if (brew.rating != null) {
        styleCounts.putIfAbsent(brew.style, () => _Tally('')).add(brew.rating);
      }
    }

    final topRated =
        beanCounts.values.where((tally) => tally.ratedCount >= 2).toList()
          ..sort((a, b) {
            final byRating = b.average!.compareTo(a.average!);
            return byRating != 0 ? byRating : b.count.compareTo(a.count);
          });

    final costs = [
      for (final brew in inRange)
        ?brewCost(brew.coffeeId, brew.doseGrams, pricePerKg, lotId: brew.lotId),
    ];

    return BrewStats._(
      coffeeCost: costs.fold(0, (sum, cost) => sum + cost),
      costedCount: costs.length,
      brews: inRange,
      days: days,
      groundGrams: doses.fold(0, (sum, dose) => sum + dose),
      doseCount: doses.length,
      ratedCount: ratings.length,
      averageRating: ratings.isEmpty
          ? null
          : ratings.reduce((a, b) => a + b) / ratings.length,
      compass: {
        for (final MapEntry(:key, :value) in compassBrews.entries)
          key: CompassCellStats(value.length, meanRating(value)),
      },
      methods: _rank(methodCounts.values.map((tally) => tally.item)),
      rankings: {
        for (final mode in StatsCount.values)
          mode: (
            origins: _coffeeRanking(originCounts, mode),
            roasters: _coffeeRanking(roasterCounts, mode),
            processes: _coffeeRanking(processCounts, mode),
            varieties: _coffeeRanking(varietyCounts, mode),
          ),
      },
      beansTried: beanCounts.length,
      roastersTried: roasterCounts.length,
      originsTried: originCounts.length,
      topRatedBeans: [for (final tally in topRated) tally.item],
      ratingByStyle: {
        for (final MapEntry(:key, :value) in styleCounts.entries)
          key: value.item,
      },
    );
  }

  /// Brews within the range.
  final List<StatsBrew> brews;

  /// Days since the later of the range start and the journal’s first brew.
  final int days;
  final double groundGrams;
  final int doseCount;
  final int ratedCount;
  final double? averageRating;

  /// Extraction compass cells keyed by (balance, strength).
  final Map<(int, int), CompassCellStats> compass;
  final List<RankedItem> methods;
  final Map<StatsCount, CoffeeRankings> rankings;

  /// Different coffees, roasters and origin countries brewed in the range.
  final int beansTried;
  final int roastersTried;
  final int originsTried;

  /// Beans with at least two rated brews, best average first.
  final List<RankedItem> topRatedBeans;
  final Map<BrewStyle, RankedItem> ratingByStyle;

  /// Value of the coffee used in the brews with a dose and a known price.
  final double coffeeCost;
  final int costedCount;

  double? get costPerCup => costedCount == 0 ? null : coffeeCost / costedCount;

  int get count => brews.length;
  double? get averageDose => doseCount == 0 ? null : groundGrams / doseCount;
  double? get brewsPerDay => days == 0 ? null : count / days;
}

/// The mean of the ratings given, ignoring missing ones; null without any.
double? meanRating(Iterable<double?> values) {
  final rated = values.whereType<double>().toList();
  return rated.isEmpty ? null : rated.reduce((a, b) => a + b) / rated.length;
}

class _Tally {
  _Tally(this.label, {this.flag});

  final String label;
  final String? flag;
  int count = 0;
  int ratedCount = 0;
  double ratingSum = 0;

  void add(double? rating) {
    count++;
    if (rating != null) {
      ratedCount++;
      ratingSum += rating;
    }
  }

  double? get average => ratedCount == 0 ? null : ratingSum / ratedCount;

  RankedItem get item =>
      RankedItem(label, count, averageRating: average, flag: flag);
}

/// Count identities within each category. Repeated blend components have
/// already been collapsed per coffee before a brew reaches this tally.
class _CoffeeTally extends _Tally {
  _CoffeeTally(super.label, {super.flag});

  final _coffees = <String>{};
  final _bags = <String>{};
  final _linked = _Tally('');

  void record(StatsBrew brew) {
    add(brew.rating);
    _coffees.add(brew.coffeeId);
    final bag = brew.lotId;
    if (bag != null && bag.isNotEmpty) {
      _bags.add(bag);
      _linked.add(brew.rating);
    }
  }

  RankedItem forMode(StatsCount mode) => RankedItem(
    label,
    switch (mode) {
      StatsCount.brews => count,
      StatsCount.bags => _bags.length,
      StatsCount.coffees => _coffees.length,
    },
    averageRating: mode == StatsCount.bags ? _linked.average : average,
    flag: flag,
  );
}

List<RankedItem> _coffeeRanking(
  Map<String, _CoffeeTally> counts,
  StatsCount mode,
) => _rank(counts.values.map((tally) => tally.forMode(mode)));

List<RankedItem> _rank(Iterable<RankedItem> items) =>
    items.where((item) => item.count > 0).toList()..sort((a, b) {
      final byCount = b.count.compareTo(a.count);
      return byCount != 0
          ? byCount
          : a.label.toLowerCase().compareTo(b.label.toLowerCase());
    });

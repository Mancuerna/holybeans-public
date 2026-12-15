import 'dart:math' as math;

/// Illustrative low / central / high scenarios, in mg. See docs/SOURCES.md.
class Caffeine {
  const Caffeine(this.low, this.mg, this.high);
  static const zero = Caffeine(0, 0, 0);
  final double low;
  final double mg;
  final double high;

  Caffeine operator +(Caffeine other) =>
      Caffeine(low + other.low, mg + other.mg, high + other.high);
  Caffeine operator *(double factor) =>
      Caffeine(low * factor, mg * factor, high * factor);

  /// Per-gram estimates for regular arabica. Interpolate between measured
  /// espresso ratios and cap at the endpoints to avoid counting dilution.
  static Caffeine _regular(String name, String? category, double? ratio) {
    final method = name.toLowerCase().replaceAll(RegExp(r'[\s_-]'), '');
    if (method.contains('moka') || method.contains('italiana')) {
      return const Caffeine(5, 8, 12);
    }
    if (method.contains('coldbrew')) return const Caffeine(6, 9, 12);
    if (method.contains('aeropress')) return const Caffeine(6, 8, 11);
    if (category == 'espresso' ||
        method.contains('espresso') ||
        method.contains('ristretto') ||
        method.contains('lungo')) {
      final r = (ratio ?? 2).clamp(1.0, 3.0);
      const short = Caffeine(4, 6, 8);
      const doubleShot = Caffeine(6, 8, 10);
      const long = Caffeine(7, 9.5, 12);
      return r <= 2
          ? short * (2 - r) + doubleShot * (r - 1)
          : doubleShot * (3 - r) + long * (r - 2);
    }
    if (category == 'immersion' ||
        method.contains('frenchpress') ||
        method.contains('francesa')) {
      return const Caffeine(5, 8, 11);
    }
    if (category == 'pourover' ||
        category == 'percolation' ||
        RegExp('v60|chemex|filter|filtro|pourover|kalita|drip')
            .hasMatch(method)) {
      return const Caffeine(3, 9, 12);
    }
    return const Caffeine(3, 8, 12);
  }

  static Caffeine? estimate({
    required double? dose,
    required String method,
    String? category,
    double? beverage,
    int consumedPercent = 100,
    int decafPercent = 0,
    int robustaPercent = 0,
  }) {
    if (consumedPercent == 0) return zero;
    if (dose == null || !dose.isFinite || dose <= 0) return null;
    final ratio = beverage != null && beverage.isFinite && beverage > 0
        ? beverage / dose
        : null;
    final arabica = _regular(method, category, ratio);
    final regular = arabica * (1 + 0.7 * robustaPercent / 100);
    const decaf = Caffeine(0.1, 0.3, 1);
    final fraction = decafPercent / 100;
    return (regular * (1 - fraction) + decaf * fraction) *
        (dose * consumedPercent / 100);
  }
}

class CaffeineDrink {
  const CaffeineDrink({
    required this.at,
    required this.coffee,
    required this.method,
    required this.dose,
    required this.percent,
    required this.amount,
  });
  final DateTime at;
  final String coffee;
  final String method;
  final double? dose;
  final int percent;
  final Caffeine? amount;
}

class CaffeineDay {
  CaffeineDay(this.date);
  final DateTime date;
  final drinks = <CaffeineDrink>[];
  Caffeine total = Caffeine.zero;
  int missing = 0;
  DateTime? last;

  void _add(CaffeineDrink drink) {
    drinks.add(drink);
    if (drink.percent == 0) return;
    if (last == null || drink.at.isAfter(last!)) last = drink.at;
    if (drink.amount case final amount?) {
      total += amount;
    } else {
      missing++;
    }
  }
}

DateTime _day(DateTime date, [int offset = 0]) =>
    DateTime(date.year, date.month, date.day + offset);

class CaffeineLog {
  CaffeineLog(Iterable<CaffeineDrink> drinks, this.now) {
    today = CaffeineDay(_day(now));
    days[today.date] = today;
    for (final drink in drinks) {
      if (drink.at.isAfter(now)) {
        if (_nextDrink == null || drink.at.isBefore(_nextDrink!)) {
          _nextDrink = drink.at;
        }
        continue;
      }
      final date = _day(drink.at);
      (days[date] ??= CaffeineDay(date))._add(drink);
      final elapsed = now.difference(drink.at);
      if (elapsed < window) {
        remaining += residual(drink.amount?.mg ?? 0, elapsed);
        if (drink.amount == null) missingRecent++;
      }
    }
  }
  final DateTime now;
  late final CaffeineDay today;
  final days = <DateTime, CaffeineDay>{};
  double remaining = 0;
  int missingRecent = 0;

  DateTime? _nextDrink;

  /// Only the history view can skip minute ticks. The live projection still
  /// needs a fresh estimate of remaining caffeine on every tick.
  bool historyCurrentAt(DateTime time) =>
      !time.isBefore(now) &&
      _day(time) == today.date &&
      (_nextDrink == null || time.isBefore(_nextDrink!));

  static const window = Duration(hours: 48);

  static double residual(
    double mg,
    Duration elapsed, {
    int halfLifeHours = 4,
  }) =>
      mg *
      math.pow(
        0.5,
        elapsed.inMilliseconds / Duration.millisecondsPerHour / halfLifeHours,
      );

  List<CaffeineDay> recent(int count) => [
    for (var i = count - 1; i >= 0; i--)
      days[_day(now, -i)] ?? CaffeineDay(_day(now, -i)),
  ];

  /// Daily average includes calendar days without entries. A missing dose
  /// makes it a partial estimate, just like the corresponding daily total.
  double average(int count) =>
      recent(count).fold<double>(0, (a, b) => a + b.total.mg) / count;

  /// Median local clock time of the last drink on each drinking day.
  int? get usualLastMinute {
    final times = [
      for (final day in recent(30))
        if (day.last case final t?) t.hour * 60 + t.minute,
    ]..sort();
    if (times.isEmpty) return null;
    return ((times[(times.length - 1) ~/ 2] + times[times.length ~/ 2]) / 2)
        .round();
  }
}

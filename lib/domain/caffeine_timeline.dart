import 'package:holybeans/domain/caffeine.dart';

/// A full cup, independent of how much of the original brew was consumed.
class CaffeineRecipe {
  const CaffeineRecipe({
    required this.method,
    required this.dose,
    required this.amount,
    this.coffee,
    this.favorite = false,
    this.beverage,
  });

  final String? coffee;
  final String method;
  final double dose;
  final double? beverage;
  final bool favorite;
  final Caffeine amount;
}

/// The next occurrence of a local wall-clock time, even across a DST change.
DateTime nextBedtime(DateTime now, int minute) {
  DateTime onDay(int offset) => DateTime(
    now.year,
    now.month,
    now.day + offset,
    minute ~/ 60,
    minute % 60,
  );
  final today = onDay(0);
  return today.isAfter(now) ? today : onDay(1);
}

/// Snapshot of the same 48-hour intake used by the home counter. A simulated
/// cup is consumed at "now" and never becomes part of the journal.
class CaffeineTimeline {
  CaffeineTimeline(this.log, int bedtimeMinute, {this.extraMg = 0})
    : bedtime = nextBedtime(log.now, bedtimeMinute) {
    final earliest = now.subtract(const Duration(hours: 4));
    start = earliest.isBefore(log.today.date) ? earliest : log.today.date;
    final horizon = now.add(const Duration(hours: 12));
    final afterBed = bedtime.add(const Duration(hours: 2));
    end = horizon.isAfter(afterBed) ? horizon : afterBed;
    for (final day in log.days.values) {
      for (final drink in day.drinks) {
        final mg = drink.amount?.mg ?? 0;
        if (mg == 0 || now.difference(drink.at) >= CaffeineLog.window) continue;
        if (drink.at.isBefore(start)) {
          _initial += _decay(_dose(mg), start.difference(drink.at));
        } else {
          _doses.update(drink.at, (v) => v + mg, ifAbsent: () => mg);
        }
      }
    }
    peaks = _doses.keys.toList()..sort();
  }

  final CaffeineLog log;
  final double extraMg;
  final DateTime bedtime;
  DateTime get now => log.now;
  late final DateTime start;
  late final DateTime end;
  late final List<DateTime> peaks;
  Caffeine _initial = Caffeine.zero;
  late final _remaining = _historyAt(now);
  final _doses = <DateTime, double>{};

  double doseAt(DateTime time) => _doses[time] ?? 0;

  // Hold each dose fixed across scenarios. Only the half-life varies.
  static Caffeine _dose(double mg) => Caffeine(mg, mg, mg);

  static Caffeine _decay(Caffeine amount, Duration elapsed) => Caffeine(
    CaffeineLog.residual(amount.low, elapsed, halfLifeHours: 2),
    CaffeineLog.residual(amount.mg, elapsed),
    CaffeineLog.residual(amount.high, elapsed, halfLifeHours: 8),
  );

  Caffeine _historyAt(DateTime time) {
    var amount = _decay(_initial, time.difference(start));
    for (final peak in peaks) {
      if (peak.isAfter(time)) break;
      amount += _decay(_dose(doseAt(peak)), time.difference(peak));
    }
    return amount;
  }

  /// Remaining mg for half-lives of 2, 4 and 8 hours, respectively.
  Caffeine estimatesAt(DateTime time, {bool simulated = false}) {
    if (time.isBefore(now)) return _historyAt(time);
    final extra = simulated ? extraMg : 0;
    return _decay(
      Caffeine(
        _remaining.low + extra,
        log.remaining + extra,
        _remaining.high + extra,
      ),
      time.difference(now),
    );
  }

  double at(DateTime time, {bool simulated = false}) =>
      estimatesAt(time, simulated: simulated).mg;

  double bedtimeWith(double additionalMg) => CaffeineLog.residual(
    log.remaining + additionalMg,
    bedtime.difference(now),
  );
}

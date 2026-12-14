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
          _initial += CaffeineLog.residual(mg, start.difference(drink.at));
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
  double _initial = 0;
  final _doses = <DateTime, double>{};

  double doseAt(DateTime time) => _doses[time] ?? 0;

  double at(DateTime time, {bool simulated = false}) {
    if (!time.isBefore(now)) {
      return CaffeineLog.residual(
        log.remaining + (simulated ? extraMg : 0),
        time.difference(now),
      );
    }
    var mg = CaffeineLog.residual(_initial, time.difference(start));
    for (final peak in peaks) {
      if (peak.isAfter(time)) break;
      mg += CaffeineLog.residual(doseAt(peak), time.difference(peak));
    }
    return mg;
  }

  double bedtimeWith(double additionalMg) => CaffeineLog.residual(
    log.remaining + additionalMg,
    bedtime.difference(now),
  );
}

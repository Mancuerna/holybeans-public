import 'dart:math' as math;

import 'package:holybeans/domain/calendar_days.dart';

typedef StockDose = ({DateTime at, double? grams});
typedef ConsumptionDay = ({DateTime date, double grams, int missing});

/// Complete local dates, represented as UTC calendar labels so DST doesn't
/// change their length. An earlier brew establishes coverage, never consumption.
List<ConsumptionDay> consumptionHistory(
  DateTime now,
  Iterable<StockDose> doses,
) {
  final today = calendarDay(now);
  final totals = List.filled(30, 0.0);
  final missing = List.filled(30, 0);
  var length = 0;
  for (final dose in doses) {
    final age = calendarDaysBetween(dose.at, today);
    if (age <= 0) continue;
    length = math.max(length, math.min(age, 30));
    if (age > 30) continue;
    final grams = dose.grams;
    if (grams == null || !grams.isFinite || grams <= 0) {
      missing[age - 1]++;
    } else {
      totals[age - 1] += grams;
    }
  }
  return [
    for (var age = length; age > 0; age--)
      (
        date: today.subtract(Duration(days: age)),
        grams: totals[age - 1],
        missing: missing[age - 1],
      ),
  ];
}

class StockForecast {
  StockForecast(List<ConsumptionDay> history, int period, this.stock)
    : days = history.skip(math.max(0, history.length - period)).toList();

  final List<ConsumptionDay> days;
  final double stock;
  late final total = days.fold(0.0, (sum, day) => sum + day.grams);
  late final daily = days.isEmpty ? 0.0 : total / days.length;
  late final missing = days.fold(0, (sum, day) => sum + day.missing);

  /// First daily sample at zero. Avoid overflowing calendar arithmetic with
  /// implausible imported quantities or tiny doses.
  int? get endDay {
    if (daily <= 0 || !daily.isFinite || stock <= 0) return null;
    final duration = stock / daily;
    if (!duration.isFinite || duration > 36500) return null;
    return math.max(1, (duration - 1e-9).ceil());
  }

  double remaining(int day) =>
      day == endDay ? 0 : math.max(0, stock - daily * day);
}

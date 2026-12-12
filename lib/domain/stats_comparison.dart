import 'package:holybeans/domain/brew_stats.dart';

/// Compare year to date with the same dates last year, and rolling
/// periods with the immediately preceding window. Null for all time.
({List<T> brews, DateTime now})? previousPeriod<T>(
  List<T> brews,
  StatsRange range,
  DateTime now, {
  required int Function(T brew) brewedAtMs,
}) {
  final start = range.start(now);
  if (start == null) return null;
  final end = range == StatsRange.thisYear
      ? DateTime.utc(
          now.year - 1,
          now.month,
          now.month == 2 && now.day == 29 ? 28 : now.day,
        )
      : start.subtract(const Duration(days: 1));
  return (
    brews: [
      for (final brew in brews)
        if (!statsDay(DateTime.fromMillisecondsSinceEpoch(brewedAtMs(brew)))
            .isAfter(end))
          brew,
    ],
    now: end,
  );
}

/// How much [current] changed from [previous], as a share: 0.18 is 18 %
/// more. Null when either is unknown or there is nothing to compare with.
double? relativeChange(num? current, num? previous) {
  if (current == null || previous == null || previous == 0) return null;
  return (current - previous) / previous;
}

/// The times of the user's best shots: the middle half (from the first to
/// the third quartile) of the espresso times rated at least [minRating].
/// Null with fewer than [minShots] such shots, so a couple of brews do not
/// draw a range.
({int from, int to})? bestShotTimes(
  Iterable<({int seconds, double? rating})> shots, {
  double minRating = 8,
  int minShots = 5,
}) {
  final times = [
    for (final shot in shots)
      if ((shot.rating ?? -1) >= minRating && shot.seconds > 0) shot.seconds,
  ]..sort();
  if (times.length < minShots) return null;
  int at(double share) {
    final position = (times.length - 1) * share;
    final low = position.floor();
    final high = position.ceil();
    return (times[low] + (times[high] - times[low]) * (position - low)).round();
  }

  return (from: at(.25), to: at(.75));
}

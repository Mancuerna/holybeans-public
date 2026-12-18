import 'package:holybeans/data/database/app_database.dart';

typedef WaterScore = ({
  String id,
  String name,
  int brews,
  int rated,
  double? average,
});

typedef WaterGroup = ({
  String? coffeeId,
  String? method,
  List<WaterScore> scores,
});

/// Snapshot for the selected stats period. Profile IDs survive renames and
/// prevent identically named bottles from being combined. Older methods with
/// no catalog link can still be compared by their recorded name.
class WaterResults {
  WaterResults._(this.overall, this.byMethod, this.matched, this.count);

  factory WaterResults.fromBrews(Iterable<Brew> brews) {
    final overall = _Group();
    final methods = <(String?, String), _Group>{};
    final pairs = <(String, (String?, String)), _Group>{};
    var count = 0;
    for (final brew in brews) {
      final id = brew.waterProfileId;
      if (id == null) continue;
      count++;
      final method = (
        brew.methodId,
        brew.methodId == null ? brew.methodName : '',
      );
      overall.add(brew, id);
      methods
          .putIfAbsent(method, () => _Group(method: brew.methodName))
          .add(brew, id);
      pairs
          .putIfAbsent((
            brew.coffeeId,
            method,
          ), () => _Group(method: brew.methodName, coffeeId: brew.coffeeId))
          .add(brew, id);
    }
    List<WaterGroup> groups(Iterable<_Group> values) {
      final comparable =
          values.where((group) => group.scores.length > 1).toList()
            ..sort((a, b) => b.last.compareTo(a.last));
      return [for (final group in comparable) group.finish()];
    }

    return WaterResults._(
      overall.finish(),
      groups(methods.values),
      groups(pairs.values),
      count,
    );
  }

  final WaterGroup overall;
  final List<WaterGroup> byMethod;
  final List<WaterGroup> matched;
  final int count;
}

class _Group {
  _Group({this.method, this.coffeeId});
  final String? method;
  final String? coffeeId;
  final scores = <String, _Score>{};
  int last = 0;

  void add(Brew brew, String id) {
    if (brew.brewedAtMs > last) last = brew.brewedAtMs;
    final score = scores.putIfAbsent(
      id,
      () => _Score(id, brew.waterProfileName ?? ''),
    );
    score.brews++;
    if (brew.rating case final rating?) {
      score.rated++;
      score.total += rating;
    }
  }

  WaterGroup finish() {
    final rows = scores.values.map((score) => score.finish()).toList()
      ..sort((a, b) {
        final rating = (b.average ?? -1).compareTo(a.average ?? -1);
        if (rating != 0) return rating;
        final count = b.rated.compareTo(a.rated);
        return count != 0 ? count : a.name.compareTo(b.name);
      });
    return (coffeeId: coffeeId, method: method, scores: rows);
  }
}

class _Score {
  _Score(this.id, this.name);
  final String id;
  final String name;
  int brews = 0;
  int rated = 0;
  double total = 0;

  WaterScore finish() => (
    id: id,
    name: name,
    brews: brews,
    rated: rated,
    average: rated == 0 ? null : total / rated,
  );
}

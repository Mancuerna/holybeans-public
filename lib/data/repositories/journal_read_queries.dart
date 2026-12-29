import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_overview.dart';
import 'package:holybeans/data/repositories/history_tools.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';
import 'package:holybeans/domain/stock_forecast.dart';

/// Exclude unbounded detail text before SQLite transfers a row to the UI.
String brewPreviewColumns(
  AppDatabase database, {
  String alias = 'b',
  bool notes = false,
}) => database.brews.$columns
    .map((column) {
      final name = column.$name;
      return (name == 'notes' && !notes) || name == 'pour_phases_json'
          ? 'NULL AS "$name"'
          : '$alias."$name"';
    })
    .join(', ');

class JournalReadQueries {
  JournalReadQueries(this.database);
  final AppDatabase database;

  Future<List<String>> brewToolNames(String brewId) async {
    final selections = await (database.select(
      database.brewToolSelections,
    )..where((row) => row.brewId.equals(brewId))).get();
    if (selections.isEmpty) return const [];
    final tools = await database.select(database.methodTools).get();
    return HistoryTools(tools).selectedNames(selections);
  }

  /// Both windows in one indexed read on opening Available. One older
  /// record distinguishes a new journal from quiet days in an existing one.
  Future<List<ConsumptionDay>> stockConsumption(DateTime now) async {
    final start = DateTime(now.year, now.month, now.day - 30);
    final today = DateTime(now.year, now.month, now.day);
    final rows = await database
        .customSelect(
          '''
      SELECT brewed_at_ms, dose_grams FROM brews
      WHERE brewed_at_ms >= ?1 AND brewed_at_ms < ?2
      UNION ALL
      SELECT * FROM (
        SELECT brewed_at_ms, dose_grams FROM brews
        WHERE brewed_at_ms < ?1 ORDER BY brewed_at_ms DESC LIMIT 1
      )
    ''',
          variables: [
            Variable(start.millisecondsSinceEpoch),
            Variable(today.millisecondsSinceEpoch),
          ],
        )
        .get();
    return consumptionHistory(
      now,
      rows.map(
        (row) => (
          at: DateTime.fromMillisecondsSinceEpoch(
            row.read<int>('brewed_at_ms'),
          ),
          grams: row.readNullable<double>('dose_grams'),
        ),
      ),
    );
  }

  /// The three newest brews (including archived ones) and every active
  /// favourite for this coffee. Only the previews needed by its sheet are read.
  Stream<List<Brew>> watchCoffeeBrewHighlights(String coffeeId) => database
      .customSelect(
        '''
        SELECT ${brewPreviewColumns(database)} FROM display_brews b WHERE b.id IN (
          SELECT id FROM (
            SELECT id FROM brews WHERE coffee_id = ?1
            ORDER BY brewed_at_ms DESC, created_at_ms DESC, id ASC LIMIT 3
          )
          UNION
          SELECT id FROM brews
          WHERE coffee_id = ?1 AND archived_at_ms IS NULL AND is_favorite = 1
        ) ORDER BY brewed_at_ms DESC, created_at_ms DESC, id ASC
        ''',
        variables: [Variable(coffeeId)],
        readsFrom: database.brewDisplaySources,
      )
      .watch()
      .map((rows) => [for (final row in rows) database.brews.map(row.data)]);

  Stream<int> watchRevision() => database
      .customSelect(
        'SELECT coalesce(max(revision), 0) AS revision FROM temp.brew_changes',
        readsFrom: database.brewDisplaySources,
      )
      .watchSingle()
      .map((row) => row.read<int>('revision'))
      .distinct();

  Future<int> revision() async =>
      (await database
              .customSelect(
                'SELECT coalesce(max(revision), 0) AS revision FROM temp.brew_changes',
              )
              .getSingle())
          .read<int>('revision');

  Stream<BrewOverview> watchOverview() async* {
    BrewOverview? previous;
    int? lastRevision;
    await for (final _ in watchRevision()) {
      final result = await database.transaction(() async {
        final current = await revision();
        if (previous != null && current == lastRevision) {
          return (summary: previous, revision: current);
        }
        return (
          summary: await overview(
            previous: previous,
            sinceRevision: lastRevision,
          ),
          revision: current,
        );
      });
      if (identical(previous, result.summary)) continue;
      previous = result.summary;
      lastRevision = result.revision;
      yield result.summary;
    }
  }

  Future<BrewOverview> overview({
    DateTime? now,
    BrewOverview? previous,
    int? sinceRevision,
  }) => database.transaction(() async {
    final changed = previous == null || sinceRevision == null
        ? null
        : {
            for (final row
                in await database
                    .customSelect(
                      'SELECT coffee_id FROM temp.brew_coffee_changes WHERE revision > ?',
                      variables: [Variable(sinceRevision)],
                    )
                    .get())
              row.read<String>('coffee_id'),
          };
    // Revision is an internal integer. Keep the dirty-ID selection in SQLite
    // rather than generating a parameter for every coffee in a bulk restore.
    String affected(String column) => changed == null
        ? '1'
        : '$column IN (SELECT coffee_id FROM temp.brew_coffee_changes WHERE revision > $sinceRevision)';
    Map<String, T> retained<T>(Map<String, T>? values) => {
      if (changed != null && values != null)
        for (final entry in values.entries)
          if (!changed.contains(entry.key)) entry.key: entry.value,
    };
    List<Brew> previews(List<Brew> rows, List<Brew>? old) =>
        [
          if (changed != null && old != null)
            ...old.where((brew) => !changed.contains(brew.coffeeId)),
          ...rows,
        ]..sort((a, b) {
          final date = b.brewedAtMs.compareTo(a.brewedAtMs);
          if (date != 0) return date;
          final created = b.createdAtMs.compareTo(a.createdAtMs);
          return created != 0 ? created : a.id.compareTo(b.id);
        });
    final groups = await database.customSelect('''
      SELECT coffee_id, count(*) AS n,
        sum(CASE WHEN rating BETWEEN 0 AND 10 THEN 1 ELSE 0 END) AS rated,
        coalesce(sum(CASE WHEN rating BETWEEN 0 AND 10 THEN rating ELSE 0 END), 0.0) AS total,
        max(brewed_at_ms) AS last_ms, min(created_at_ms) AS first_ms FROM brews WHERE ${affected('coffee_id')} GROUP BY coffee_id
    ''').get();
    final recentRows = await database
        .customSelect(
          'SELECT coffee_id, brewed_at_ms, count(*) AS n FROM brews WHERE brewed_at_ms >= ? AND ${affected('coffee_id')} GROUP BY coffee_id, brewed_at_ms',
          variables: [
            Variable(
              (now ?? DateTime.now())
                  .subtract(const Duration(days: 7))
                  .millisecondsSinceEpoch,
            ),
          ],
        )
        .get();
    final years = await database.customSelect('''
      SELECT coffee_id, min(brewed_at_ms) AS at_ms FROM brews WHERE ${affected('coffee_id')}
      GROUP BY coffee_id, strftime('%Y', brewed_at_ms / 1000, 'unixepoch', 'localtime')
    ''').get();
    // Group the bounded ID lookups before resolving display names. A recent
    // brew can also be the active recipe and the last active brew.
    final rows = await database.customSelect('''
      WITH picks(id, recent, seed, latest) AS (
        SELECT r.id, 1, 0, 0 FROM coffees c CROSS JOIN brews r
        WHERE ${affected('c.id')} AND r.id IN (
          SELECT id FROM brews WHERE coffee_id = c.id
          ORDER BY brewed_at_ms DESC, created_at_ms DESC, id ASC LIMIT 3
        )
        UNION ALL
        SELECT (
          SELECT id FROM brews WHERE coffee_id = c.id AND archived_at_ms IS NULL
          ORDER BY is_favorite DESC, brewed_at_ms DESC, created_at_ms DESC, id ASC LIMIT 1
        ), 0, 1, 0 FROM coffees c WHERE ${affected('c.id')}
        UNION ALL
        SELECT (
          SELECT id FROM brews WHERE coffee_id = c.id AND archived_at_ms IS NULL
          ORDER BY brewed_at_ms DESC, created_at_ms DESC, id ASC LIMIT 1
        ), 0, 0, 1 FROM coffees c WHERE ${affected('c.id')}
      )
      SELECT ${brewPreviewColumns(database)}, p.recent, p.seed, p.latest
      FROM (
        SELECT id, max(recent) AS recent, max(seed) AS seed, max(latest) AS latest
        FROM picks GROUP BY id
      ) p CROSS JOIN display_brews b WHERE b.id = p.id
    ''').get();
    final recent = <Brew>[];
    final latest = <Brew>[];
    final seeds = retained(previous?.seeds);
    for (final row in rows) {
      final brew = database.brews.map(row.data);
      if (row.read<int>('recent') == 1) recent.add(brew);
      if (row.read<int>('latest') == 1) latest.add(brew);
      if (row.read<int>('seed') == 1) seeds[brew.coffeeId] = brew;
    }
    final doses = await database.customSelect('''
      SELECT b.coffee_id, b.dose_grams FROM coffees c CROSS JOIN brews b
      WHERE ${affected('c.id')} AND b.id IN (
        SELECT id FROM brews WHERE coffee_id = c.id AND dose_grams IS NOT NULL
        ORDER BY brewed_at_ms DESC, created_at_ms DESC, id ASC LIMIT 5
      )
    ''').get();
    final doseGroups = <String, List<double>>{};
    for (final row in doses) {
      (doseGroups[row.read<String>('coffee_id')] ??= []).add(
        row.read<double>('dose_grams'),
      );
    }
    final byCoffee = retained(previous?.byCoffee)
      ..addAll({
        for (final row in groups)
          row.read<String>('coffee_id'): (
            count: row.read<int>('n'),
            rated: row.read<int>('rated'),
            ratingSum: row.read<double>('total'),
            lastMs: row.read<int>('last_ms'),
            firstCreatedMs: row.read<int>('first_ms'),
          ),
      });
    final yearsByCoffee = retained(previous?.yearsByCoffee);
    for (final row in years) {
      (yearsByCoffee[row.read<String>('coffee_id')] ??= []).add(
        row.read<int>('at_ms'),
      );
    }
    final datesByCoffee = retained(previous?.recentDatesByCoffee);
    for (final row in recentRows) {
      (datesByCoffee[row.read<String>('coffee_id')] ??= {})[row.read<int>(
        'brewed_at_ms',
      )] = row.read<int>(
        'n',
      );
    }
    final recentDates = <int, int>{};
    final cutoff = (now ?? DateTime.now())
        .subtract(const Duration(days: 7))
        .millisecondsSinceEpoch;
    for (final dates in datesByCoffee.values) {
      for (final entry in dates.entries) {
        if (entry.key >= cutoff) {
          recentDates.update(
            entry.key,
            (count) => count + entry.value,
            ifAbsent: () => entry.value,
          );
        }
      }
    }
    final yearDates = <int, int>{};
    for (final dates in yearsByCoffee.values) {
      for (final date in dates) {
        final year = DateTime.fromMillisecondsSinceEpoch(date).year;
        if (!yearDates.containsKey(year) || date < yearDates[year]!) {
          yearDates[year] = date;
        }
      }
    }
    int? firstCreated;
    for (final totals in byCoffee.values) {
      if (firstCreated == null || totals.firstCreatedMs < firstCreated) {
        firstCreated = totals.firstCreatedMs;
      }
    }
    return BrewOverview(
      byCoffee: Map.unmodifiable(byCoffee),
      previews: List.unmodifiable(previews(recent, previous?.previews)),
      latestActive: List.unmodifiable(previews(latest, previous?.latestActive)),
      seeds: Map.unmodifiable(seeds),
      doses: Map.unmodifiable(
        retained(previous?.doses)..addAll({
          for (final entry in doseGroups.entries)
            entry.key: _median(entry.value),
        }),
      ),
      weekCount: recentDates.values.fold(0, (sum, n) => sum + n),
      recentDates: Map.unmodifiable(recentDates),
      firstCreatedMs: firstCreated,
      yearDates: List.unmodifiable(yearDates.values),
      yearsByCoffee: Map.unmodifiable({
        for (final entry in yearsByCoffee.entries)
          entry.key: List<int>.unmodifiable(entry.value),
      }),
      recentDatesByCoffee: Map.unmodifiable({
        for (final entry in datesByCoffee.entries)
          entry.key: Map<int, int>.unmodifiable(entry.value),
      }),
    );
  });

  static double _median(List<double> values) {
    values.sort();
    final middle = values.length ~/ 2;
    return values.length.isOdd
        ? values[middle]
        : (values[middle - 1] + values[middle]) / 2;
  }

  static const _caffeineSelect = '''
    SELECT b.brewed_at_ms, b.consumed_percent, b.is_favorite, b.dose_grams, b.beverage_grams,
           coalesce(m.name, b.method_name) AS method, m.category,
           c.name, c.is_decaf, c.robusta_percent, c.decaf_percent
    FROM brews b JOIN coffees c ON c.id = b.coffee_id
    LEFT JOIN brew_methods m ON m.id = b.method_id
    ''';

  static Caffeine? _estimate(QueryRow row, int percent) => Caffeine.estimate(
    dose: row.readNullable<double>('dose_grams'),
    method: row.read<String>('method'),
    category: row.readNullable<String>('category'),
    beverage: row.readNullable<double>('beverage_grams'),
    consumedPercent: percent,
    decafPercent: row.read<bool>('is_decaf')
        ? 100
        : row.readNullable<int>('decaf_percent') ?? 0,
    robustaPercent: row.readNullable<int>('robusta_percent') ?? 0,
  );

  /// Fetch only when the simulator opens. Include older favourites even
  /// when they are outside the recent window or were originally shared.
  Future<List<CaffeineRecipe>> caffeineRecipes(DateTime now) async {
    final rows = await database
        .customSelect(
          '''
      $_caffeineSelect
      WHERE b.id IN (
        SELECT id FROM (
          SELECT id FROM brews WHERE archived_at_ms IS NULL AND dose_grams > 0
            AND brewed_at_ms <= ?1
          ORDER BY brewed_at_ms DESC, created_at_ms DESC, id LIMIT 30
        )
        UNION
        SELECT id FROM brews WHERE is_favorite = 1 AND archived_at_ms IS NULL
          AND dose_grams > 0 AND brewed_at_ms <= ?1
      )
      ORDER BY b.is_favorite DESC, b.brewed_at_ms DESC, b.created_at_ms DESC, b.id
    ''',
          variables: [Variable(now.millisecondsSinceEpoch)],
        )
        .get();
    return [
      for (final row in rows)
        if (_estimate(row, 100) case final amount?)
          CaffeineRecipe(
            coffee: row.read<String>('name'),
            method: row.read<String>('method'),
            dose: row.read<double>('dose_grams'),
            beverage: row.readNullable<double>('beverage_grams'),
            favorite: row.read<bool>('is_favorite'),
            amount: amount,
          ),
    ];
  }

  /// Home only reads a recent window. Archived beans and brews still
  /// count, just as in the journal statistics.
  Stream<List<CaffeineDrink>> watchCaffeine({
    DateTime? since,
    DateTime? before,
    String? excludeBrewId,
  }) => database
      .customSelect(
        '''
    $_caffeineSelect
    WHERE 1 = 1
    ${since == null ? '' : 'AND b.brewed_at_ms >= ?'}
    ${before == null ? '' : 'AND b.brewed_at_ms < ?'}
    ${excludeBrewId == null ? '' : 'AND b.id != ?'}
    ORDER BY b.brewed_at_ms DESC, b.created_at_ms DESC, b.id ASC
    ''',
        variables: [
          if (since != null) Variable(since.millisecondsSinceEpoch),
          if (before != null) Variable(before.millisecondsSinceEpoch),
          if (excludeBrewId != null) Variable(excludeBrewId),
        ],
        readsFrom: {database.brews, database.coffees, database.brewMethods},
      )
      .watch()
      .map(
        (rows) => rows
            .map((row) {
              final dose = row.readNullable<double>('dose_grams');
              final percent = row.readNullable<int>('consumed_percent') ?? 100;
              final method = row.read<String>('method');
              return CaffeineDrink(
                at: DateTime.fromMillisecondsSinceEpoch(
                  row.read<int>('brewed_at_ms'),
                ),
                coffee: row.read<String>('name'),
                method: method,
                dose: dose,
                percent: percent,
                amount: _estimate(row, percent),
              );
            })
            .toList(growable: false),
      );

  /// Analytics load only while requested and never transfer long notes.
  Stream<List<Brew>> watchAnalytics({bool ratedOnly = false}) => database
      .customSelect(
        'SELECT ${brewPreviewColumns(database)} FROM display_brews b ${ratedOnly ? 'WHERE b.rating IS NOT NULL' : ''} ORDER BY b.brewed_at_ms DESC, b.created_at_ms DESC, b.id ASC',
        readsFrom: database.brewDisplaySources,
      )
      .watch()
      .map(
        (rows) => rows
            .map((row) => database.brews.map(row.data))
            .toList(growable: false),
      );

  Future<List<Brew>> analytics() => watchAnalytics().first;
}

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/history_matcher.dart';
import 'package:holybeans/data/repositories/history_query.dart';
import 'package:holybeans/data/repositories/history_tools.dart';
import 'package:holybeans/data/repositories/journal_read_queries.dart';

typedef HistoryCursor = ({int brewed, int created, String id});
typedef HistoryPage = ({
  List<Brew> rows,
  HistoryCursor? next,
  bool more,
  int revision,
});

class StaleHistoryPage implements Exception {}

class HistoryPages {
  HistoryPages(this.reads);
  final JournalReadQueries reads;
  static const pageSize = 50;

  Stream<List<MethodTool>> watchTools() => reads.database
      .customSelect(
        'SELECT 1',
        readsFrom: {
          reads.database.methodTools,
          reads.database.brewToolSelections,
        },
      )
      .watch()
      .asyncMap((_) => reads.database.select(reads.database.methodTools).get());

  Future<List<String>> methods() async => [
    for (final row
        in await reads.database
            .customSelect(
              'SELECT DISTINCT method_name FROM display_brews ORDER BY lower(method_name)',
            )
            .get())
      row.read<String>('method_name'),
  ];

  Future<Map<String, String>> waters() async => {
    for (final row in await reads.database.customSelect('''
      SELECT w.id, w.name FROM water_profiles w
      WHERE EXISTS (SELECT 1 FROM brews b WHERE b.water_profile_id = w.id)
      ORDER BY lower(w.name), w.id
    ''').get())
      row.read<String>('id'): row.read<String>('name'),
  };

  Future<List<String>> grinders() async => [
    for (final row
        in await reads.database
            .customSelect(
              "SELECT DISTINCT grinder_name FROM display_brews WHERE trim(grinder_name) <> '' ORDER BY lower(grinder_name)",
            )
            .get())
      row.read<String>('grinder_name'),
  ];

  Future<HistoryPage> page(
    HistoryQuery query,
    List<Coffee> coffees, {
    HistoryCursor? after,
    int? expectedRevision,
    bool Function()? cancelled,
  }) async {
    final matcher = HistoryMatcher();
    try {
      final database = reads.database;
      final revision = await reads.revision();
      if (expectedRevision != null && expectedRevision != revision) {
        throw StaleHistoryPage();
      }
      final result = <Brew>[];
      final toolGroups = query.toolIds.isEmpty
          ? const <Set<String>>[]
          : HistoryTools(await database.select(database.methodTools).get())
                .groups(query.toolIds);
      var cursor = after;
      while (true) {
        if (cancelled?.call() ?? false) throw StaleHistoryPage();
        final conditions = <String>[];
        final variables = <Variable>[];
        void where(String expression, Object value) {
          conditions.add(expression);
          variables.add(switch (value) {
            final String value => Variable(value),
            final int value => Variable(value),
            final double value => Variable(value),
            _ => throw ArgumentError.value(value),
          });
        }

        if (!query.archived) conditions.add('b.archived_at_ms IS NULL');
        for (final ids in toolGroups) {
          conditions.add(
            'EXISTS (SELECT 1 FROM brew_tool_selections selected '
            'WHERE selected.brew_id = b.id AND selected.tool_id IN '
            '(${List.filled(ids.length, '?').join(',')}))',
          );
          variables.addAll(ids.map(Variable.new));
        }
        if (query.coffeeId != null) where('b.coffee_id = ?', query.coffeeId!);
        if (query.waterProfileId case final water?) {
          where('b.water_profile_id = ?', water);
        }
        if (query.methodId != null) {
          conditions.add(
            '(b.method_id = ? OR (b.method_id IS NULL AND b.method_name = ?))',
          );
          variables.addAll([
            Variable(query.methodId),
            Variable(query.methodName),
          ]);
        } else if (query.methodName != null) {
          where('b.method_name = ?', query.methodName!);
        }
        if (query.grinderName case final grinder?) {
          where('b.grinder_name = ?', grinder);
        }
        if (query.startMs != null) where('b.brewed_at_ms >= ?', query.startMs!);
        if (query.endMs != null) where('b.brewed_at_ms < ?', query.endMs!);
        if (query.minimumRating != null) {
          where('b.rating >= ?', query.minimumRating!);
        }
        if (cursor != null) {
          conditions.add(
            '(b.brewed_at_ms ${query.ascending ? '>' : '<'} ? OR '
            '(b.brewed_at_ms = ? AND (b.created_at_ms < ? OR '
            '(b.created_at_ms = ? AND b.id > ?))))',
          );
          variables.addAll([
            Variable(cursor.brewed),
            Variable(cursor.brewed),
            Variable(cursor.created),
            Variable(cursor.created),
            Variable(cursor.id),
          ]);
        }
        final batch = await database
            .customSelect(
              'SELECT ${brewPreviewColumns(database, notes: query.text.isNotEmpty)} FROM display_brews b '
              '${conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}'} '
              'ORDER BY b.brewed_at_ms ${query.ascending ? 'ASC' : 'DESC'}, b.created_at_ms DESC, b.id ASC LIMIT 64',
              variables: variables,
            )
            .get();
        final rows = batch
            .map((row) => database.brews.map(row.data))
            .toList(growable: false);
        // Accessory matches have already been restricted in SQLite.
        final request = (
          brews: rows,
          coffees: coffees,
          query: query,
          toolMatches: null,
        );
        // Small bounded batches finish faster than starting an isolate. Long
        // notes and metadata stay off the UI thread even in a small journal.
        final textSize =
            rows.fold<int>(
              0,
              (sum, brew) =>
                  sum +
                  (brew.notes?.length ?? 0) +
                  brew.methodName.length +
                  (brew.grinderName?.length ?? 0),
            ) +
            coffees.fold<int>(
              0,
              (sum, coffee) => sum + coffee.name.length + coffee.roaster.length,
            );
        final matches = query.text.isEmpty
            ? [for (var i = 0; i < rows.length; i++) i]
            : textSize <= 16384
            ? _matchingIndices(request)
            : await matcher.match(request);
        final matching = matches.toSet();
        for (var i = 0; i < rows.length; i++) {
          final row = rows[i];
          if (matching.contains(i)) {
            if (result.length == pageSize) {
              if (await reads.revision() != revision) throw StaleHistoryPage();
              return (
                rows: List<Brew>.unmodifiable(result),
                next: cursor,
                more: true,
                revision: revision,
              );
            }
            result.add(row.copyWith(notes: const Value(null)));
          }
          cursor = (
            brewed: row.brewedAtMs,
            created: row.createdAtMs,
            id: row.id,
          );
        }
        if (await reads.revision() != revision) throw StaleHistoryPage();
        if (rows.length < 64) {
          return (
            rows: List<Brew>.unmodifiable(result),
            next: cursor,
            more: false,
            revision: revision,
          );
        }
      }
    } finally {
      await matcher.dispose();
    }
  }

  static List<int> _matchingIndices(HistoryRequest request) =>
      selectHistory(request);
}

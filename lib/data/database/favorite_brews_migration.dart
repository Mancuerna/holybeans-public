part of 'app_database.dart';

extension _FavoriteBrewsMigration on AppDatabase {
  /// Brews marked as favourite or best brew in BeanConqueror before
  /// favourites existed here, kept in their imported JSON.
  Future<void> _favoritesFromBeanconqueror() async {
    final rows = await customSelect('''
      SELECT b.id, b.coffee_id, b.method_id, b.rating, b.brewed_at_ms,
          p.raw_json
        FROM brews b
        JOIN import_records r
          ON r.local_id = b.id AND r.source = 'beanconqueror' AND r.kind = 'brew'
        JOIN legacy_payloads p ON p.import_record_id = r.id
        WHERE b.method_id IS NOT NULL
    ''').get();
    final candidates = <FavoriteCandidate>[];
    for (final row in rows) {
      final Object? json;
      try {
        json = jsonDecode(row.read<String>('raw_json'));
      } on FormatException {
        continue;
      }
      if (json is! Map) continue;
      final best = json['best_brew'] == true;
      if (!best && json['favourite'] != true) continue;
      candidates.add((
        id: row.read<String>('id'),
        coffeeId: row.read<String>('coffee_id'),
        methodId: row.read<String>('method_id'),
        best: best,
        rating: row.readNullable<double>('rating'),
        brewedAtMs: row.read<int>('brewed_at_ms'),
      ));
    }
    for (final id in pickFavorites(candidates)) {
      await customUpdate(
        'UPDATE brews SET is_favorite = 1 WHERE id = ?',
        variables: [Variable.withString(id)],
        updates: {brews},
      );
    }
  }
}

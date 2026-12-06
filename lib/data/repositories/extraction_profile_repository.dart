import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/base_extraction_profiles.dart';
import 'package:holybeans/domain/extraction_profile.dart';

typedef LibraryProfile = ({
  ExtractionProfile profile,
  bool favorite,
  bool base,
});

class ExtractionProfileRepository {
  ExtractionProfileRepository(this.database);
  final AppDatabase database;

  Stream<List<ExtractionProfileRow>> watch() =>
      (database.select(database.extractionProfiles)..orderBy([
            (r) => OrderingTerm.desc(r.isFavorite),
            (r) => OrderingTerm.desc(r.lastUsedAtMs),
            (r) => OrderingTerm.desc(r.updatedAtMs),
          ]))
          .watch();

  Stream<List<LibraryProfile>> watchLibrary() async* {
    final catalog = await BaseExtractionProfiles.catalog;
    await for (final rows in watch()) {
      final favorites = {for (final row in rows) row.id: row.isFavorite};
      final profiles = <LibraryProfile>[
        for (final p in catalog.values)
          (profile: p, favorite: favorites[p.id] ?? false, base: true),
        for (final row in rows)
          if (!catalog.containsKey(row.id))
            (
              profile: ExtractionProfile.decode(row.dataJson),
              favorite: row.isFavorite,
              base: false,
            ),
      ];
      profiles.sort((a, b) {
        final order = a.profile.name.toLowerCase().compareTo(
          b.profile.name.toLowerCase(),
        );
        return order == 0 ? a.profile.id.compareTo(b.profile.id) : order;
      });
      yield profiles;
    }
  }

  Future<void> _requireEditable(String id) async {
    if (await BaseExtractionProfiles.find(id) != null) {
      throw StateError('Read-only base profile');
    }
  }

  Future<void> save(ExtractionProfile profile) async {
    await _requireEditable(profile.id);
    profile.validate();
    await database
        .into(database.extractionProfiles)
        .insertOnConflictUpdate(
          ExtractionProfilesCompanion(
            id: Value(profile.id),
            dataJson: Value(profile.encode()),
            updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
  }

  Future<void> favorite(String id, bool value) async {
    await _updateMetadata(
      id,
      ExtractionProfilesCompanion(isFavorite: Value(value)),
    );
  }

  Future<void> used(String id) => _updateMetadata(
    id,
    ExtractionProfilesCompanion(
      lastUsedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
    ),
  );

  Future<void> _updateMetadata(
    String id,
    ExtractionProfilesCompanion changes,
  ) async {
    final base = await BaseExtractionProfiles.find(id);
    if (base != null) {
      // Base curves live in the app bundle. Create a backing row only when
      // the user has metadata to preserve, including in journal backups.
      await database
          .into(database.extractionProfiles)
          .insertOnConflictUpdate(
            changes.copyWith(
              id: Value(id),
              dataJson: Value(base.encode()),
              updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
            ),
          );
    } else {
      await (database.update(
        database.extractionProfiles,
      )..where((r) => r.id.equals(id))).write(changes);
    }
  }

  Future<void> delete(String id) async {
    await _requireEditable(id);
    await (database.delete(
      database.extractionProfiles,
    )..where((r) => r.id.equals(id))).go();
  }
}

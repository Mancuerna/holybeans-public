import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/cafe_repository.dart';
import 'package:holybeans/data/repositories/photos_repository.dart';
import 'package:holybeans/data/repositories/recordings_repository.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';
import 'package:holybeans/domain/beanconqueror/bq_values.dart';
import 'package:holybeans/domain/favorite_brews.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:uuid/uuid.dart';

part 'beanconqueror_repository/beanstats.dart';
part 'beanconqueror_repository/writer.dart';

/// What an import from BeanConqueror added.
class BqImportSummary {
  const BqImportSummary({
    required this.coffees,
    required this.brews,
    required this.methods,
    required this.grinders,
    required this.waters,
    required this.photos,
    this.curves = 0,
    this.linked = 0,
    this.roasters = 0,
    this.tools = 0,
    this.updated = 0,
  });

  final int coffees;
  final int brews;
  final int methods;
  final int grinders;
  final int waters;
  final int photos;
  final int curves;
  final int linked;
  final int roasters;
  final int tools;

  /// Beans and brews brought up to date with BeanConqueror.
  final int updated;
}

/// Applies BeanConqueror plans atomically using photo and recording repositories.
class BeanconquerorRepository {
  BeanconquerorRepository(
    this.database,
    this._photos,
    this._recordings, {
    this.importSource = source,
  });
  final AppDatabase database;
  final Uuid _uuid = const Uuid();
  final PhotoRepository _photos;
  final RecordingRepository _recordings;

  final String importSource;

  static const source = 'beanconqueror';

  /// What an import has to know about the journal: previous imports,
  /// catalog names and freezer labels.
  Future<BqJournal> beanconquerorJournal() async {
    final records = await (database.select(
      database.importRecords,
    )..where((row) => row.source.equals(importSource))).get();
    final imported = <String, Map<String, String>>{};
    final fingerprints = <String, Map<String, String>>{};
    final importedAt = <String, int>{};
    for (final record in records) {
      imported.putIfAbsent(record.kind, () => {})[record.externalId] =
          record.localId ?? '';
      fingerprints.putIfAbsent(record.kind, () => {})[record.externalId] =
          record.fingerprint;
      if (record.localId case final id?) importedAt[id] = record.importedAtMs;
    }
    // Coffees and brews saved here after they were imported.
    Future<Set<String>> editedIds<T extends Table, D>(
      TableInfo<T, D> table,
      GeneratedColumn<String> id,
      GeneratedColumn<int> updatedAt,
    ) async {
      final rows = await (database.selectOnly(
        table,
      )..addColumns([id, updatedAt])).get();
      return {
        for (final row in rows)
          if (row.read(updatedAt)! >
              (importedAt[row.read(id)!] ?? row.read(updatedAt)!))
            row.read(id)!,
      };
    }

    Future<Map<String, String>> byName<T extends Table, D>(
      TableInfo<T, D> table,
      GeneratedColumn<String> id,
      GeneratedColumn<String> name,
    ) async {
      final rows = await (database.selectOnly(
        table,
      )..addColumns([id, name])).get();
      return {
        for (final row in rows)
          row.read(name)!.trim().toLowerCase(): row.read(id)!,
      };
    }

    Future<Set<String>> values<T extends Table, D>(
      TableInfo<T, D> table,
      GeneratedColumn<String> column,
    ) async => {
      for (final row in await (database.selectOnly(
        table,
        distinct: true,
      )..addColumns([column])).get())
        row.read(column)!,
    };

    final original = <String, Map<String, (String, int)>>{};
    if (importSource == 'beanstats') {
      final previous = await (database.select(
        database.importRecords,
      )..where((row) => row.source.equals(source))).get();
      for (final r in previous) {
        if (r.localId case final id?) {
          original.putIfAbsent(r.kind, () => {})[r.externalId.toLowerCase()] = (
            id,
            r.importedAtMs,
          );
        }
      }
    }
    return BqJournal(
      beanstats:
          importSource == 'beanstats' && imported.containsKey(BqKind.bean)
          ? await _beanstatsSnapshots()
          : const {},
      beanconquerorOrigins: original,
      imported: imported,
      fingerprints: fingerprints,
      editedHere: {
        ...await editedIds(
          database.coffees,
          database.coffees.id,
          database.coffees.updatedAtMs,
        ),
        ...await editedIds(
          database.brews,
          database.brews.id,
          database.brews.updatedAtMs,
        ),
      },
      methodsByName: await byName(
        database.brewMethods,
        database.brewMethods.id,
        database.brewMethods.name,
      ),
      grindersByName: await byName(
        database.grinders,
        database.grinders.id,
        database.grinders.name,
      ),
      watersByName: await byName(
        database.waterProfiles,
        database.waterProfiles.id,
        database.waterProfiles.name,
      ),
      frozenLabels: await values(
        database.frozenPortions,
        database.frozenPortions.label,
      ),
      withCurves: await values(database.brewCurves, database.brewCurves.brewId),
      withPhotos: {
        ...await values(database.coffeePhotos, database.coffeePhotos.coffeeId),
        ...await values(database.brewPhotos, database.brewPhotos.brewId),
      },
    );
  }

  /// Writes [plan] in one transaction. [photos] maps BeanConqueror photo
  /// file names to the names they were stored under; references to
  /// missing photos are left out.
  Future<BqImportSummary> importBeanconqueror(
    BqImportPlan plan, {
    Set<BeanstatsChoice> choices = const {},
    Map<String, String> photos = const {},
    Map<String, ShotCurve> curves = const {},
    Future<ShotCurve?> Function(String)? readCurve,
  }) => database.transaction(() async {
    Future<ShotCurve?> recording(String? name) async {
      if (name == null) return null;
      return curves[name] ?? await readCurve?.call(name);
    }

    final journal = await beanconquerorJournal();
    for (final change in plan.changedCoffees) {
      final before = change.beanstats?.before;
      if (before == null) continue;
      final current = journal.beanstats[change.localId];
      if (current == null ||
          before.needsLotArchive != current.needsLotArchive ||
          jsonEncode(before.source) != jsonEncode(current.source) ||
          BeanstatsField.values.any(
            (f) => before.local[f] != current.local[f],
          )) {
        throw StateError('Coffee changed since import preview');
      }
    }
    final writer = _BqWriter(
      this,
      known: journal.imported,
      photos: photos,
      recording: recording,
    );
    for (final (origin, localId, importedAt) in plan.aliases) {
      writer.remember(
        origin,
        origin.kind == BqKind.bean ? 'coffee' : 'brew',
        localId,
        importedAt: importedAt,
      );
    }
    for (final (origin, drink) in plan.cafeDrinks) {
      final names = writer.stored(drink.photos);
      final id = await CafeRepository(database)
          .save(drink, importedPhotos: names);
      writer.photoCount += names.length;
      writer.remember(origin, 'cafeDrink', id);
    }
    for (final (origin, name) in plan.roasters) {
      final id = await RoasterRegistry(database).resolve(name);
      if (id != null) writer.remember(origin, 'roaster', id);
    }
    for (final tool in plan.tools) {
      final id = _uuid.v4();
      await database
          .into(database.methodTools)
          .insert(
            MethodToolsCompanion.insert(
              id: id,
              name: tool.name,
              archivedAtMs: Value(tool.archived ? writer.now : null),
            ),
          );
      writer.remember(tool.origin, 'tool', id);
    }
    final newMethods = await writer.writeMethods(plan.methods);
    final newGrinders = await writer.writeGrinders(plan.grinders);
    final newWaters = await writer.writeWaters(plan.waters);
    await writer.writeCoffees(plan.coffees);
    final methodNames = {
      for (final row in await database.select(database.brewMethods).get())
        row.id: row.name,
    };
    final grinderNames = {
      for (final row in await database.select(database.grinders).get())
        row.id: row.name,
    };
    Future<int> addBrews() async {
      final count = await writer.addBrews(
        plan.brews,
        methodNames: methodNames,
        grinderNames: grinderNames,
      );
      await writer.completeEarlier(plan.updates);
      return count;
    }

    // Beanstats can keep a local archive choice. Resolve the owners first,
    // even when a large import flushes new brews in several batches.
    final earlierCount = importSource == 'beanstats' ? null : await addBrews();
    final changes = await _applyBqChanges(
      plan,
      writer: writer,
      choices: choices,
      methodNames: methodNames,
      grinderNames: grinderNames,
    );
    final brewCount = earlierCount ?? await addBrews();
    await writer.flush();
    if (importSource == 'beanstats') {
      await _rememberBeanstats(plan, writer, choices);
    }
    await RoasterRegistry(database).backfill();
    await _adoptBqFavorites(writer.favorites);
    return BqImportSummary(
      coffees: plan.coffees.length,
      linked: plan.aliases.length,
      roasters: plan.roasters.length,
      tools: plan.tools.length,
      brews: brewCount + plan.cafeDrinks.length,
      methods: newMethods,
      grinders: newGrinders,
      waters: newWaters,
      photos: writer.photoCount + changes.photos,
      curves: writer.curveCount + changes.curves,
      updated: changes.updated,
    );
  });

  static FavoriteCandidate _bqFavorite(
    String id,
    String coffeeId,
    String methodId,
    PlannedBrew brew,
  ) => (
    id: id,
    coffeeId: coffeeId,
    methodId: methodId,
    best: brew.isBestBrew,
    rating: brew.rating,
    brewedAtMs: brew.brewedAtMs,
  );

  /// Brews marked in BeanConqueror become the favourite of their coffee and
  /// method, unless the pair has one here already (local choices win).
  Future<void> _adoptBqFavorites(List<FavoriteCandidate> candidates) async {
    final chosen = pickFavorites(candidates);
    for (final candidate in candidates) {
      if (!chosen.contains(candidate.id)) continue;
      final taken =
          await (database.select(database.brews)
                ..where(
                  (row) =>
                      row.coffeeId.equals(candidate.coffeeId) &
                      row.methodId.equals(candidate.methodId) &
                      row.isFavorite.equals(true),
                )
                ..limit(1))
              .getSingleOrNull();
      if (taken != null) continue;
      await (database.update(database.brews)
            ..where((row) => row.id.equals(candidate.id)))
          .write(const BrewsCompanion(isFavorite: Value(true)));
    }
  }

  /// Brings beans and brews that changed in BeanConqueror, and not here,
  /// up to date. Only Beanstats reconciles stock. Returns how many changed and
  /// the curves and photos they brought.
  Future<({int updated, int curves, int photos})> _applyBqChanges(
    BqImportPlan plan, {
    required _BqWriter writer,
    required Set<BeanstatsChoice> choices,
    required Map<String, String> methodNames,
    required Map<String, String> grinderNames,
  }) async {
    // The record keeps the new version and counts as imported now.
    Future<void> refresh(BqOrigin origin) async {
      final record =
          await (database.select(database.importRecords)..where(
                (row) =>
                    row.source.equals(importSource) &
                    row.kind.equals(origin.kind) &
                    row.externalId.equals(origin.externalId),
              ))
              .getSingle();
      final rawJson = origin.rawJson;
      await (database.update(
        database.importRecords,
      )..where((row) => row.id.equals(record.id))).write(
        ImportRecordsCompanion(
          fingerprint: Value(bqFingerprint(rawJson)),
          importedAtMs: Value(writer.now),
        ),
      );
      await database
          .into(database.legacyPayloads)
          .insertOnConflictUpdate(
            LegacyPayloadsCompanion.insert(
              importRecordId: record.id,
              rawJson: rawJson,
            ),
          );
    }

    var updated = 0;
    var curveCount = 0;
    var photoCount = 0;
    for (final PlannedChange(:localId, planned: coffee, :beanstats)
        in plan.changedCoffees) {
      final selected = beanstats?.selected(localId, choices);
      final current = await (database.select(
        database.coffees,
      )..where((row) => row.id.equals(localId))).getSingleOrNull();
      if (current == null) continue;
      final originalLot = await writer.lotOf(localId);
      final updateStock = selected?.contains(BeanstatsField.stock) == true;
      final updateDetails =
          selected == null || selected.contains(BeanstatsField.details);
      if (originalLot != null && updateStock) {
        await writer.syncStock(localId, originalLot, coffee);
      }
      if (updateDetails) {
        await (database.update(
          database.coffees,
        )..where((row) => row.id.equals(localId))).write(
          CoffeesCompanion(
            name: Value(coffee.name),
            roaster: Value(coffee.roaster),
            notes: Value(coffee.notes),
            paidPriceCents: Value(coffee.paidPriceCents),
            rating: Value(coffee.rating),
            roastLevel: Value(coffee.roastLevel),
            flavorProfile: Value(coffee.flavorProfile),
            // Marking a favourite here is not an edit, so the coffee may be
            // updated; a heart set on either side stays.
            isFavorite: Value(current.isFavorite || coffee.isFavorite),
            isDecaf: Value(coffee.isDecaf),
            shopUrl: Value(coffee.shopUrl),
            updatedAtMs: Value(writer.now),
          ),
        );
        await (database.delete(
          database.coffeeComponents,
        )..where((row) => row.coffeeId.equals(localId))).go();
        for (final (position, component) in coffee.components.indexed) {
          await database
              .into(database.coffeeComponents)
              .insert(
                CoffeeComponentsCompanion.insert(
                  id: _uuid.v4(),
                  coffeeId: localId,
                  position: position,
                  country: Value(component.country),
                  region: Value(component.region),
                  farm: Value(component.farm),
                  producer: Value(component.producer),
                  variety: Value(component.variety),
                  process: Value(component.process),
                  altitudeMeters: Value(component.altitudeMeters),
                  altitudeMaxMeters: Value(component.altitudeMaxMeters),
                  harvest: Value(component.harvest),
                ),
              );
        }
        if (originalLot case final lotId?) {
          final update = database.update(database.coffeeLots)
            ..where((row) => row.id.equals(lotId));
          // A coffee-only edit must not invalidate undo of a measured
          // balance. That check uses the bag's last modification time.
          if (selected != null) {
            update.where(
              (row) =>
                  row.roastDate.isNotExp(
                    Variable<String>(coffee.lot.roastDate),
                  ) |
                  row.purchasePriceCents.isNotExp(
                    Variable<int>(coffee.paidPriceCents),
                  ) |
                  row.purchaseDate.isNotExp(
                    Variable<String>(coffee.lot.purchaseDate),
                  ),
            );
          }
          await update.write(
            CoffeeLotsCompanion(
              roastDate: Value(coffee.lot.roastDate),
              purchasePriceCents: Value(coffee.paidPriceCents),
              purchaseDate: Value(coffee.lot.purchaseDate),
              openedDate: selected == null
                  ? Value(coffee.lot.openedDate)
                  : const Value.absent(),
              initialGrams: selected == null
                  ? Value(coffee.lot.initialGrams)
                  : const Value.absent(),
              updatedAtMs: Value(writer.now),
            ),
          );
        }
      }
      // A repeated backup can repair an old archived balance without
      // replacing the user's choice of coffee details.
      final archived = coffee.archivedAtMs;
      if (updateDetails || beanstats?.repairArchive == true) {
        final additional =
            await (database.select(database.coffeeLots)
                  ..where(
                    (l) =>
                        l.coffeeId.equals(localId) &
                        l.separatePurchase.equals(true),
                  )
                  ..limit(1))
                .getSingleOrNull();
        if (beanstats != null && originalLot != null) {
          // The original bag follows the coffee, unless a newer purchase
          // keeps the coffee active while the original is retired.
          final lotArchive = updateDetails || additional != null
              ? archived
              : current.archivedAtMs;
          // Keep locally managed stock accessible on repurchase, regardless
          // of whether the purchase or the source archive arrived first.
          final keepLocalStock =
              lotArchive != null &&
              !updateStock &&
              beanstats.before.edited.contains(BeanstatsField.stock) &&
              (additional != null ||
                  beanstats.before.frozen > 0 ||
                  await _hasStockAdjustment(originalLot));
          if (!keepLocalStock && (updateDetails || lotArchive != null)) {
            await (database.update(database.coffeeLots)
                  ..where((l) => l.id.equals(originalLot)))
                .write(CoffeeLotsCompanion(archivedAtMs: Value(lotArchive)));
          }
        } else if (additional != null && originalLot != null) {
          final frozen =
              await (database.select(database.frozenPortions)
                    ..where(
                      (p) =>
                          p.lotId.equals(originalLot) &
                          p.remainingGrams.isBiggerThanValue(0),
                    )
                    ..limit(1))
                  .getSingleOrNull();
          await (database.update(
            database.coffeeLots,
          )..where((l) => l.id.equals(originalLot))).write(
            CoffeeLotsCompanion(
              archivedAtMs: Value(frozen == null ? archived : null),
            ),
          );
        }
        final archiveChanged = beanstats == null
            ? (archived != null) != (current.archivedAtMs != null)
            : archived != current.archivedAtMs;
        if (updateDetails && additional == null && archiveChanged) {
          await (database.update(database.coffees)
                ..where((row) => row.id.equals(localId)))
              .write(CoffeesCompanion(archivedAtMs: Value(archived)));
          await (database.update(database.brews)..where(
                (row) =>
                    row.coffeeId.equals(localId) &
                    (archived == null || current.archivedAtMs != null
                        ? row.archivedByCoffee.equals(true)
                        : row.archivedAtMs.isNull()),
              ))
              .write(
                BrewsCompanion(
                  archivedAtMs: Value(archived),
                  archivedByCoffee: Value(archived != null),
                ),
              );
        }
      }
      final files = writer.stored(coffee.photos);
      if (files.isNotEmpty) {
        final existing = await _photos.coffeePhotos(localId);
        if (selected?.contains(BeanstatsField.photo) == true) {
          await _photos.setCoffeePhotos(localId, [
            files.first,
            ...existing.skip(1),
          ]);
          photoCount++;
        } else if (selected == null && existing.isEmpty) {
          await _photos.setCoffeePhotos(localId, files);
          photoCount += files.length;
        }
      }
      await refresh(coffee.origin);
      if (selected == null || selected.isNotEmpty) updated++;
    }

    if (importSource == 'beanstats' &&
        (plan.brews.isNotEmpty || plan.changedBrews.isNotEmpty)) {
      await writer.loadBeanstatsArchives();
    }
    for (final PlannedChange(:localId, planned: brew) in plan.changedBrews) {
      final current = await (database.select(
        database.brews,
      )..where((row) => row.id.equals(localId))).getSingleOrNull();
      final coffeeId = writer.local(BqKind.bean, brew.beanId);
      if (current == null || coffeeId == null || coffeeId.isEmpty) continue;
      final methodId = writer.local(BqKind.preparation, brew.preparationId);
      final grinderId = writer.local(BqKind.mill, brew.millId);
      if (methodId != null && brew.isFavorite) {
        writer.favorites.add(_bqFavorite(localId, coffeeId, methodId, brew));
      }
      final methodName = methodNames[methodId] ?? brew.methodName;
      final jug = await writer.jugOf(brew, methodId, methodName);
      final lotId = coffeeId == current.coffeeId
          ? current.lotId
          : await writer.lotOf(coffeeId);
      // An independently archived brew keeps its own date when reassigned.
      final followOwner =
          importSource == 'beanstats' &&
          coffeeId != current.coffeeId &&
          (current.archivedAtMs == null || current.archivedByCoffee == true);
      final archive = writer.brewArchive(coffeeId, lotId, brew);
      await (database.update(
        database.brews,
      )..where((row) => row.id.equals(localId))).write(
        BrewsCompanion(
          // A favourite that moved to another coffee or method leaves it.
          isFavorite: Value(
            current.isFavorite &&
                current.coffeeId == coffeeId &&
                current.methodId == methodId,
          ),
          coffeeId: Value(coffeeId),
          lotId: Value(lotId),
          archivedAtMs: followOwner ? Value(archive.at) : const Value.absent(),
          archivedByCoffee: followOwner
              ? Value(archive.byCoffee)
              : const Value.absent(),
          methodId: Value(methodId),
          grinderId: Value(grinderId),
          waterProfileId: Value(writer.local(BqKind.water, brew.waterId)),
          waterProfileName: Value(brew.waterName),
          methodName: Value(methodName),
          grinderName: Value(grinderNames[grinderId] ?? brew.grinderName),
          grindSetting: Value(brew.grindSetting),
          doseGrams: Value(brew.doseGrams),
          waterGrams: Value(brew.waterGrams),
          beverageGrams: Value(brew.beverageGrams),
          recipientId: Value(jug?.id),
          recipientName: Value(jug?.name),
          recipientGrams: Value(jug?.emptyGrams),
          timeSeconds: Value(brew.timeSeconds),
          temperatureC: Value(brew.temperatureC),
          tdsPercent: Value(brew.tdsPercent),
          pressureBar: importSource == 'beanstats'
              ? Value(brew.pressureBar)
              : const Value.absent(),
          grindRpm: Value(brew.grindRpm),
          preinfusionSeconds: Value(brew.preinfusionSeconds),
          bloomSeconds: Value(brew.bloomSeconds),
          firstDripSeconds: Value(brew.firstDripSeconds),
          profileName: Value(brew.profileName),
          rating: Value(brew.rating),
          notes: Value(brew.notes),
          brewedAtMs: Value(brew.brewedAtMs),
          updatedAtMs: Value(writer.now),
        ),
      );
      await (database.delete(
        database.brewToolSelections,
      )..where((row) => row.brewId.equals(localId))).go();
      for (final toolId in {
        for (final external in brew.toolIds)
          ?writer.local(BqKind.tool, external),
      }) {
        await database
            .into(database.brewToolSelections)
            .insert(
              BrewToolSelectionsCompanion.insert(
                brewId: localId,
                toolId: toolId,
              ),
            );
      }
      // A curve recorded since replaces the one here.
      if (await writer.recording(brew.flowProfile) case final curve?
          when !curve.isEmpty) {
        await database
            .into(database.brewCurves)
            .insertOnConflictUpdate(
              BrewCurvesCompanion.insert(
                brewId: localId,
                source: importSource,
                samplesJson: curve.toJson(),
              ),
            );
        curveCount++;
      }
      final files = writer.stored(brew.photos);
      if (files.isNotEmpty && (await _photos.brewPhotos(localId)).isEmpty) {
        await _photos.setBrewPhotos(localId, files);
        photoCount += files.length;
      }
      await refresh(brew.origin);
      updated++;
    }
    return (updated: updated, curves: curveCount, photos: photoCount);
  }
}

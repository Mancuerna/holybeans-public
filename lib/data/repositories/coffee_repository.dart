import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/catalog_validation.dart';
import 'package:holybeans/data/repositories/coffee_profile_writer.dart';
import 'package:holybeans/data/repositories/coffee_suggestions.dart';
import 'package:holybeans/data/repositories/freezer_repository.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/data/repositories/journal_record_queries.dart';
import 'package:holybeans/data/repositories/photos_repository.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/coffee_suggestions.dart';
import 'package:holybeans/domain/flavor_notes.dart';
import 'package:holybeans/domain/web_link.dart';
import 'package:uuid/uuid.dart';

/// Coffee profiles, imported cards and their associated inventory entries.
class CoffeeRepository {
  CoffeeRepository(
    this.database,
    this._freezer,
    this._photos,
    this._profile,
    this._records,
  );
  final AppDatabase database;
  final FreezerRepository _freezer;
  final PhotoRepository _photos;
  final CoffeeProfileWriter _profile;
  final JournalRecordQueries _records;
  final Uuid _uuid = const Uuid();

  /// Reads suggestions once for a bean form, including archived coffees.
  Future<CoffeeSuggestions> coffeeSuggestions() async =>
      coffeeSuggestionsFromRows(
        await (database.select(
          database.coffees,
        )..orderBy([(row) => OrderingTerm.desc(row.updatedAtMs)])).get(),
        await database.select(database.coffeeComponents).get(),
        roasterNames: (await database.select(database.roasters).get()).map(
          (r) => r.name,
        ),
      );

  /// Deletes an unused coffee and its inventory, origins and photo references.
  /// Checks all brews again inside the transaction, archived ones included.
  /// Returns photo files no longer referenced by any coffee or brew.
  Future<List<String>> deleteUnusedCoffee(String id) => database.transaction(
    () async {
      final coffee = await _records.coffee(id);
      if (coffee == null) {
        throw StateError('Coffee not found');
      }
      final brew =
          await (database.select(database.brews)
                ..where((row) => row.coffeeId.equals(id))
                ..limit(1))
              .getSingleOrNull();
      if (brew != null) throw const CoffeeHasBrewsException();
      final transfer =
          await (database.select(database.stockAdjustments)
                ..where((r) => r.coffeeId.equals(id) & r.blendLotId.isNotNull())
                ..limit(1))
              .getSingleOrNull();
      if (transfer != null || coffee.mixedAtMs != null) {
        throw StateError('Coffee belongs to a bag-end blend');
      }
      final files = await _photos.coffeePhotos(id);
      final lots = await (database.select(
        database.coffeeLots,
      )..where((row) => row.coffeeId.equals(id))).get();
      if (lots.any((lot) => lot.separatePurchase == true)) {
        throw StateError('Coffee has recorded bag purchases');
      }
      for (final lot in lots) {
        await (database.delete(
          database.frozenPortions,
        )..where((row) => row.lotId.equals(lot.id))).go();
      }
      await (database.delete(
        database.coffeeLots,
      )..where((row) => row.coffeeId.equals(id))).go();
      await (database.delete(
        database.coffeeComponents,
      )..where((row) => row.coffeeId.equals(id))).go();
      // Remove the import mapping too, so a later import can add it again.
      // Its original payload is removed by the foreign-key cascade.
      await (database.delete(database.importRecords)..where(
            (row) => row.localEntity.equals('coffee') & row.localId.equals(id),
          ))
          .go();
      await (database.delete(
        database.coffees,
      )..where((row) => row.id.equals(id))).go();
      return _photos.unreferencedPhotos(files);
    },
  );

  Future<String> createCoffee({
    required String name,
    required String roaster,
    String? country,
    String? region,
    String? farm,
    String? producer,
    String? variety,
    String? process,
    int? altitudeMeters,
    int? altitudeMaxMeters,
    String? roastDate,
    double? initialGrams,
    int? paidPriceCents,
    String? notes,
    String? roastLevel,
    String? flavorProfile,
    int? restDays,
  }) {
    final hasOrigin = [
      country,
      region,
      farm,
      producer,
      variety,
      process,
      altitudeMeters?.toString(),
      altitudeMaxMeters?.toString(),
    ].any((value) => trimOrNull(value) != null);
    return _createCoffee(
      name: name,
      roaster: roaster,
      components: hasOrigin
          ? [
              CoffeeComponentInput(
                country: country,
                region: region,
                farm: farm,
                producer: producer,
                variety: variety,
                process: process,
                altitudeMeters: altitudeMeters,
                altitudeMaxMeters: altitudeMaxMeters,
              ),
            ]
          : const [],
      roastDate: roastDate,
      initialGrams: initialGrams,
      paidPriceCents: paidPriceCents,
      notes: notes,
      roastLevel: roastLevel,
      flavorProfile: flavorProfile,
      restDays: restDays,
    );
  }

  /// Creates a coffee with an ordered list of origins, suitable for blends.
  /// An empty list is allowed for coffees whose origin is not recorded yet.
  /// Creates a coffee and, when [freeze] is given, freezes part or all of its
  /// purchased quantity in the same transaction.
  Future<String> createCoffeeWithComponents({
    required String name,
    required String roaster,
    required List<CoffeeComponentInput> components,
    String? roastDate,
    double? initialGrams,
    int? paidPriceCents,
    String? notes,
    String? roastLevel,
    String? flavorProfile,
    int? restDays,
    FreezeRequest? freeze,
    bool isDecaf = false,
    String? shopUrl,
    List<String>? photos,
  }) async => (await createCoffeeEntry(
    name: name,
    roaster: roaster,
    components: components,
    roastDate: roastDate,
    initialGrams: initialGrams,
    paidPriceCents: paidPriceCents,
    notes: notes,
    roastLevel: roastLevel,
    flavorProfile: flavorProfile,
    restDays: restDays,
    freeze: freeze,
    isDecaf: isDecaf,
    shopUrl: shopUrl,
    photos: photos,
  )).id;

  Future<({String id, String? frozenLabel})> createCoffeeEntry({
    required String name,
    required String roaster,
    required List<CoffeeComponentInput> components,
    String? roastDate,
    double? initialGrams,
    int? paidPriceCents,
    String? notes,
    String? roastLevel,
    String? flavorProfile,
    int? restDays,
    FreezeRequest? freeze,
    bool isDecaf = false,
    String? shopUrl,
    List<String>? photos,
  }) => database.transaction(() async {
    final coffeeId = await _createCoffee(
      name: name,
      roaster: roaster,
      components: components,
      roastDate: roastDate,
      initialGrams: initialGrams,
      paidPriceCents: paidPriceCents,
      notes: notes,
      roastLevel: roastLevel,
      flavorProfile: flavorProfile,
      restDays: restDays,
    );
    String? frozenLabel;
    if (freeze != null) {
      final lot = (await _records.coffeeLots(coffeeId)).single;
      final portionId = await _freezer.freezeCoffee(
        lotId: lot.id,
        grams: freeze.grams,
        frozenDate: freeze.frozenDate,
        container: freeze.container,
        notes: freeze.notes,
      );
      frozenLabel = (await (database.select(
        database.frozenPortions,
      )..where((row) => row.id.equals(portionId))).getSingle()).label;
    }
    await setCoffeeExtras(coffeeId, isDecaf: isDecaf, shopUrl: shopUrl);
    if (photos != null) await _photos.setCoffeePhotos(coffeeId, photos);
    return (id: coffeeId, frozenLabel: frozenLabel);
  });

  Future<String> _createCoffee({
    required String name,
    required String roaster,
    required List<CoffeeComponentInput> components,
    String? roastDate,
    double? initialGrams,
    int? paidPriceCents,
    String? notes,
    String? roastLevel,
    String? flavorProfile,
    int? restDays,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError.value(name, 'name');
    validateStockDate(roastDate);
    validatePositive(initialGrams, 'initialGrams');
    validateCoffeePrice(paidPriceCents);
    validateRoastLevel(roastLevel);
    validateRestDays(restDays);
    final cleanComponents = normalizeCoffeeComponents(components);
    if (cleanComponents.any((component) => component.id != null)) {
      throw ArgumentError('New coffee components cannot have existing IDs');
    }

    final coffeeId = _uuid.v4();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await database.transaction(() async {
      await database
          .into(database.coffees)
          .insert(
            Coffee(
              id: coffeeId,
              name: cleanName,
              roaster: roaster.trim(),
              notes: trimOrNull(notes),
              paidPriceCents: paidPriceCents,
              roastLevel: roastLevel,
              flavorProfile: normalizeFlavorNotes(flavorProfile),
              restDays: restDays,
              isFavorite: false,
              isDecaf: false,
              createdAtMs: now,
              updatedAtMs: now,
            ),
          );
      await RoasterRegistry(database).linkCoffee(coffeeId, roaster);
      for (var position = 0; position < cleanComponents.length; position++) {
        final component = cleanComponents[position];
        await database
            .into(database.coffeeComponents)
            .insert(
              CoffeeComponent(
                id: _uuid.v4(),
                coffeeId: coffeeId,
                position: position,
                country: component.country,
                region: component.region,
                farm: component.farm,
                producer: component.producer,
                variety: component.variety,
                process: component.process,
                altitudeMeters: component.altitudeMeters,
                altitudeMaxMeters: component.altitudeMaxMeters,
                harvest: component.harvest,
              ),
            );
      }
      await database
          .into(database.coffeeLots)
          .insert(
            CoffeeLot(
              id: _uuid.v4(),
              coffeeId: coffeeId,
              roastDate: roastDate,
              purchasePriceCents: paidPriceCents,
              initialGrams: initialGrams,
              remainingGrams: initialGrams,
              createdAtMs: now,
              updatedAtMs: now,
            ),
          );
    });
    return coffeeId;
  }

  /// An accidental additional purchase may be removed until it has dependants.
  Future<void> deleteUnusedBag(CoffeeLot expected) =>
      database.transaction(() async {
        final current = await _records.coffeeLot(expected.id);
        if (current == null) return;
        if (current != expected ||
            current.separatePurchase != true ||
            (await _records.coffee(current.coffeeId))?.archivedAtMs != null) {
          throw StateError('Bag has changed');
        }
        final used = await database.customSelect(
          """
      SELECT 1 FROM brews WHERE lot_id = ?
      UNION ALL SELECT 1 FROM stock_adjustments WHERE lot_id = ? OR blend_lot_id = ?
      UNION ALL SELECT 1 FROM frozen_portions WHERE lot_id = ?
      UNION ALL SELECT 1 FROM cupping_sessions AS s, json_tree(s.draft_json) AS j
        WHERE j.key = 'lotId' AND j.value = ?
      LIMIT 1
    """,
          variables: List.filled(5, Variable.withString(current.id)),
        ).getSingleOrNull();
        if (used != null) throw StateError('Bag has dependent entries');
        await (database.delete(
          database.coffeeLots,
        )..where((l) => l.id.equals(current.id))).go();
        await (database.update(
          database.coffees,
        )..where((c) => c.id.equals(current.coffeeId))).write(
          CoffeesCompanion(
            updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
      });

  /// Saves only the chosen physical bag. Stock edits and price edits commit together.
  Future<String> saveBag(
    String coffeeId, {
    CoffeeLot? previous,
    required String? roastDate,
    required String? purchaseDate,
    required double? grams,
    required int? priceCents,
    required String requestId,
    bool reactivate = false,
    double? freezeGrams,
    String? frozenDate,
  }) => database.transaction(() async {
    if ((freezeGrams == null) != (frozenDate == null) ||
        (previous != null && freezeGrams != null)) {
      throw ArgumentError('Initial freezing requires a new bag and a date');
    }
    validateStockDate(roastDate);
    validateStockDate(purchaseDate);
    validatePositive(grams, 'grams');
    validateCoffeePrice(priceCents);
    final owner = await _records.coffee(coffeeId);
    if (owner == null ||
        owner.archivedAtMs != null && (!reactivate || previous != null) ||
        owner.mixedAtMs != null) {
      throw StateError('Coffee is unavailable for purchases');
    }
    if (owner.archivedAtMs != null) {
      // Earlier brews remain individually archived when a new purchase
      // starts a fresh period of activity for this coffee.
      await (database.update(database.coffees)
            ..where((c) => c.id.equals(coffeeId)))
          .write(const CoffeesCompanion(archivedAtMs: Value(null)));
      await (database.update(database.brews)..where(
            (b) =>
                b.coffeeId.equals(coffeeId) & b.archivedByCoffee.equals(true),
          ))
          .write(const BrewsCompanion(archivedByCoffee: Value(false)));
    }
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    if (previous == null) {
      final already = await _records.coffeeLot(requestId);
      if (already != null) {
        if (already.coffeeId == coffeeId &&
            already.separatePurchase == true &&
            already.initialGrams == grams &&
            already.purchasePriceCents == priceCents &&
            already.purchaseDate == purchaseDate &&
            already.roastDate == roastDate) {
          return already.id;
        }
        throw StateError('Conflicting purchase');
      }
      await database
          .into(database.coffeeLots)
          .insert(
            CoffeeLot(
              id: requestId,
              coffeeId: coffeeId,
              separatePurchase: true,
              roastDate: roastDate,
              purchaseDate: purchaseDate,
              purchasePriceCents: priceCents,
              initialGrams: grams,
              remainingGrams: grams,
              createdAtMs: now,
              updatedAtMs: now,
            ),
          );
      if (freezeGrams != null) {
        await _freezer.freezeCoffee(
          lotId: requestId,
          grams: freezeGrams,
          frozenDate: frozenDate!,
        );
      }
    } else {
      final current = await _records.coffeeLot(previous.id);
      if (current != previous ||
          current == null ||
          current.coffeeId != coffeeId ||
          current.archivedAtMs != null) {
        throw StateError('Bag has changed');
      }
      await _profile.editLot(
        current,
        roastDate: roastDate,
        initialGrams: grams,
      );
      final lots = await (database.select(
        database.coffeeLots,
      )..where((l) => l.coffeeId.equals(coffeeId))).get();
      if (current.separatePurchase != true &&
          lots.where((l) => l.separatePurchase != true).length == 1) {
        await (database.update(database.coffees)
              ..where((c) => c.id.equals(coffeeId)))
            .write(CoffeesCompanion(paidPriceCents: Value(priceCents)));
      }
      await (database.update(
        database.coffeeLots,
      )..where((l) => l.id.equals(current.id))).write(
        CoffeeLotsCompanion(
          purchaseDate: Value(purchaseDate),
          updatedAtMs: Value(now),
          purchasePriceCents:
              current.separatePurchase == true ||
                  lots.where((lot) => lot.separatePurchase != true).length == 1
              ? Value(priceCents)
              : const Value.absent(),
        ),
      );
    }
    await (database.update(database.coffees)
          ..where((c) => c.id.equals(coffeeId)))
        .write(CoffeesCompanion(updatedAtMs: Value(now)));
    return previous?.id ?? requestId;
  });

  Future<void> updateCoffee({
    required String id,
    required String name,
    required String roaster,
    String? notes,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError.value(name, 'name');
    await database.transaction(() async {
      final updated =
          await (database.update(
            database.coffees,
          )..where((coffee) => coffee.id.equals(id))).write(
            CoffeesCompanion(
              name: Value(cleanName),
              roaster: Value(roaster.trim()),
              notes: Value(trimOrNull(notes)),
              updatedAtMs: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            ),
          );
      if (updated == 0) throw StateError('Coffee not found');
      await RoasterRegistry(database).linkCoffee(id, roaster);
    });
  }

  Future<void> updateCoffeeProfile({
    required String id,
    required String name,
    required String roaster,
    String? notes,
    String? country,
    String? region,
    String? farm,
    String? producer,
    String? variety,
    String? process,
    int? altitudeMeters,
    int? altitudeMaxMeters,
    required int? paidPriceCents,
    String? roastLevel,
    bool updateRoastLevel = false,
    String? flavorProfile,
    int? restDays,
    bool updateFlavorProfile = false,
    bool updateRestDays = false,
    String? inventoryLotId,
    bool createInventoryLot = false,
    String? roastDate,
    double? initialGrams,
    double? remainingGrams,
    bool updateRemainingStock = false,
    bool updateOrigin = true,
    List<CoffeeComponentInput>? originComponents,
  }) async {
    if (name.trim().isEmpty) throw ArgumentError.value(name, 'name');
    _profile.checkProfileEdit(
      paidPriceCents: paidPriceCents,
      roastLevel: updateRoastLevel ? roastLevel : null,
      checkRoastLevel: updateRoastLevel,
      restDays: updateRestDays ? restDays : null,
      checkRestDays: updateRestDays,
      altitudeMeters: altitudeMeters,
      altitudeMaxMeters: altitudeMaxMeters,
      inventoryLotId: inventoryLotId,
      createInventoryLot: createInventoryLot,
      roastDate: roastDate,
      initialGrams: initialGrams,
      remainingGrams: remainingGrams,
      updateRemainingStock: updateRemainingStock,
    );
    final cleanComponents = originComponents == null
        ? null
        : normalizeCoffeeComponents(originComponents);
    await database.transaction(() async {
      final separate =
          await (database.select(database.coffeeLots)
                ..where(
                  (l) =>
                      l.coffeeId.equals(id) & l.separatePurchase.equals(true),
                )
                ..limit(1))
              .getSingleOrNull();
      final updated =
          await (database.update(
            database.coffees,
          )..where((coffee) => coffee.id.equals(id))).write(
            CoffeesCompanion(
              name: Value(name.trim()),
              roaster: Value(roaster.trim()),
              notes: Value(trimOrNull(notes)),
              paidPriceCents: separate == null
                  ? Value(paidPriceCents)
                  : const Value.absent(),
              roastLevel: updateRoastLevel
                  ? Value(roastLevel)
                  : const Value.absent(),
              flavorProfile: updateFlavorProfile
                  ? Value(normalizeFlavorNotes(flavorProfile))
                  : const Value.absent(),
              restDays: updateRestDays ? Value(restDays) : const Value.absent(),
              updatedAtMs: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            ),
          );
      if (updated == 0) throw StateError('Coffee not found');
      await RoasterRegistry(database).linkCoffee(id, roaster);

      if (createInventoryLot) {
        await _profile.createFirstLot(
          id,
          roastDate: roastDate,
          grams: initialGrams,
        );
      } else if (inventoryLotId != null) {
        await _profile.editSingleLot(
          id,
          inventoryLotId,
          roastDate: roastDate,
          initialGrams: initialGrams,
          remainingGrams: remainingGrams,
          updateRemainingStock: updateRemainingStock,
        );
      }

      if (separate == null) {
        final historical =
            await (database.select(database.coffeeLots)
                  ..where((l) => l.coffeeId.equals(id))
                  ..limit(2))
                .get();
        if (historical.length == 1) {
          await (database.update(
            database.coffeeLots,
          )..where((l) => l.id.equals(historical.single.id))).write(
            CoffeeLotsCompanion(purchasePriceCents: Value(paidPriceCents)),
          );
        }
      }
      if (cleanComponents != null) {
        await _replaceCoffeeComponents(id, cleanComponents);
      } else if (updateOrigin) {
        await _profile.saveSingleOrigin(
          id,
          country: country,
          region: region,
          farm: farm,
          producer: producer,
          variety: variety,
          process: process,
          altitudeMeters: altitudeMeters,
          altitudeMaxMeters: altitudeMaxMeters,
        );
      }
    });
  }

  /// Atomically updates a coffee profile and replaces its ordered origins.
  /// Pass an empty [components] list to remove all saved origins.
  Future<void> updateCoffeeProfileWithComponents({
    required String id,
    required String name,
    required String roaster,
    required int? paidPriceCents,
    required List<CoffeeComponentInput> components,
    String? notes,
    String? roastLevel,
    bool updateRoastLevel = false,
    String? flavorProfile,
    int? restDays,
    bool updateFlavorProfile = false,
    bool updateRestDays = false,
    String? inventoryLotId,
    bool createInventoryLot = false,
    String? roastDate,
    double? initialGrams,
    double? remainingGrams,
    bool updateRemainingStock = false,
    bool? isDecaf,
    String? shopUrl,
    List<String>? photos,
  }) => database.transaction(() async {
    await updateCoffeeProfile(
      id: id,
      name: name,
      roaster: roaster,
      notes: notes,
      paidPriceCents: paidPriceCents,
      roastLevel: roastLevel,
      updateRoastLevel: updateRoastLevel,
      flavorProfile: flavorProfile,
      restDays: restDays,
      updateFlavorProfile: updateFlavorProfile,
      updateRestDays: updateRestDays,
      inventoryLotId: inventoryLotId,
      createInventoryLot: createInventoryLot,
      roastDate: roastDate,
      initialGrams: initialGrams,
      remainingGrams: remainingGrams,
      updateRemainingStock: updateRemainingStock,
      updateOrigin: false,
      originComponents: components,
    );
    if (isDecaf != null) {
      await setCoffeeExtras(id, isDecaf: isDecaf, shopUrl: shopUrl);
    }
    if (photos != null) await _photos.setCoffeePhotos(id, photos);
  });

  Future<void> _replaceCoffeeComponents(
    String coffeeId,
    List<CoffeeComponentInput> components,
  ) async {
    final existing = await _records.coffeeComponents(coffeeId);
    final existingById = {for (final row in existing) row.id: row};
    final componentIds = <String>{};
    for (final component in components) {
      final componentId = component.id;
      if (componentId == null) continue;
      if (!componentIds.add(componentId)) {
        throw ArgumentError.value(componentId, 'components', 'Duplicate ID');
      }
      if (!existingById.containsKey(componentId)) {
        throw StateError('Coffee component does not belong to this coffee');
      }
    }

    for (final row in existing.where((row) => !componentIds.contains(row.id))) {
      await (database.delete(
        database.coffeeComponents,
      )..where((component) => component.id.equals(row.id))).go();
    }

    final retained = existing.where((row) => componentIds.contains(row.id));
    final maxPosition = existing.fold<int>(
      -1,
      (max, row) => row.position > max ? row.position : max,
    );
    var temporaryPosition = maxPosition + existing.length + 1;
    for (final row in retained) {
      await (database.update(
        database.coffeeComponents,
      )..where((component) => component.id.equals(row.id))).write(
        CoffeeComponentsCompanion(position: Value(temporaryPosition++)),
      );
    }

    for (var position = 0; position < components.length; position++) {
      final input = components[position];
      final id = input.id ?? _uuid.v4();
      final row = CoffeeComponent(
        id: id,
        coffeeId: coffeeId,
        position: position,
        country: input.country,
        region: input.region,
        farm: input.farm,
        producer: input.producer,
        variety: input.variety,
        process: input.process,
        altitudeMeters: input.altitudeMeters,
        altitudeMaxMeters: input.altitudeMaxMeters,
        harvest: input.harvest,
      );
      if (input.id == null) {
        await database.into(database.coffeeComponents).insert(row);
      } else {
        await database.update(database.coffeeComponents).replace(row);
      }
    }
  }

  Future<void> setCoffeeArchived(
    String id, {
    required bool archived,
    double? rating,
  }) => database.transaction(() async {
    if (archived) validateBrewRating(rating, 'rating');
    final coffee = await (database.select(
      database.coffees,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (coffee == null) throw StateError('Coffee not found');
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await (database.update(
      database.coffees,
    )..where((row) => row.id.equals(id))).write(
      CoffeesCompanion(
        archivedAtMs: Value(archived ? now : null),
        rating: archived ? Value(rating) : const Value.absent(),
        updatedAtMs: Value(now),
      ),
    );

    await (database.update(database.brews)..where(
          (brew) =>
              brew.coffeeId.equals(id) &
              (archived
                  ? brew.archivedAtMs.isNull()
                  : brew.archivedByCoffee.equals(true)),
        ))
        .write(
          BrewsCompanion(
            archivedAtMs: Value(archived ? now : null),
            archivedByCoffee: Value(archived),
            updatedAtMs: Value(now),
          ),
        );
  });

  Future<void> setCoffeeFavorite(String id, {required bool favorite}) async {
    final updated =
        await (database.update(database.coffees)
              ..where((coffee) => coffee.id.equals(id)))
            .write(CoffeesCompanion(isFavorite: Value(favorite)));
    if (updated == 0) throw StateError('Coffee not found');
  }

  /// Adds the coffee a card describes, with its bag, as a new coffee;
  /// returns its ID.
  Future<String> createCoffeeFromCard(SharedBean bean) =>
      database.transaction(() async {
        final id = await createCoffeeWithComponents(
          name: bean.name,
          roaster: bean.roaster,
          components: [
            for (final origin in bean.origins)
              CoffeeComponentInput(
                country: origin.country,
                region: origin.region,
                farm: origin.farm,
                producer: origin.producer,
                variety: origin.variety,
                process: origin.process,
                altitudeMeters: origin.altitudeMeters,
                altitudeMaxMeters: origin.altitudeMaxMeters,
                harvest: origin.harvest,
              ),
          ],
          roastDate: bean.roastDate,
          initialGrams: bean.bagGrams,
          paidPriceCents: bean.priceCents,
          roastLevel: bean.roastLevel,
          flavorProfile: bean.flavorProfile,
        );
        await setCoffeeExtras(id, isDecaf: bean.decaf, shopUrl: bean.shopUrl);
        return id;
      });

  /// Whether the coffee is decaf, and its shop page; blank clears it.
  Future<void> setCoffeeExtras(
    String id, {
    required bool isDecaf,
    String? shopUrl,
  }) async {
    final String? link;
    try {
      link = normalizeWebLink(shopUrl);
    } on FormatException {
      throw ArgumentError.value(shopUrl, 'shopUrl');
    }
    final updated =
        await (database.update(
          database.coffees,
        )..where((coffee) => coffee.id.equals(id))).write(
          CoffeesCompanion(isDecaf: Value(isDecaf), shopUrl: Value(link)),
        );
    if (updated == 0) throw StateError('Coffee not found');
  }
}

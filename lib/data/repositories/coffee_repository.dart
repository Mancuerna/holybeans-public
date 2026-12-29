import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/catalog_validation.dart';
import 'package:holybeans/data/repositories/coffee_commands.dart';
import 'package:holybeans/data/repositories/coffee_profile_writer.dart';
import 'package:holybeans/data/repositories/coffee_suggestions.dart';
import 'package:holybeans/data/repositories/freezer_repository.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/data/repositories/journal_record_queries.dart';
import 'package:holybeans/data/repositories/photos_repository.dart';
import 'package:holybeans/data/repositories/stock.dart' show unfrozenGrams;
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/coffee_suggestions.dart';
import 'package:holybeans/domain/flavor_notes.dart';
import 'package:holybeans/domain/freeze_reminder.dart';
import 'package:holybeans/domain/web_link.dart';
import 'package:uuid/uuid.dart';

part 'coffee_bag_writer.dart';

/// Coffee profiles, imported cards and their associated inventory entries.
class CoffeeRepository with _CoffeeBagWriter, CoffeeCommands {
  CoffeeRepository(
    this.database,
    this._freezer,
    this._photos,
    this._profile,
    this._records,
  );
  @override
  final AppDatabase database;
  @override
  final FreezerRepository _freezer;
  final PhotoRepository _photos;
  @override
  final CoffeeProfileWriter _profile;
  @override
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
      await _checkCuppingReference('coffeeId', id);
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

  /// Read all related rows from one snapshot before opening the form.
  Future<
    ({
      List<CoffeeComponent> components,
      List<CoffeeLot> lots,
      List<String> photos,
    })
  >
  editorData(String id) => database.transaction(
    () async => (
      components: await _records.coffeeComponents(id),
      lots: await _records.coffeeLots(id),
      photos: await _photos.coffeePhotos(id),
    ),
  );

  @override
  Future<CoffeeEntryResult> insertCoffee(CoffeeEntryInput input) =>
      database.transaction(() async {
        final coffeeId = await _createCoffee(input);
        final freeze = input.freeze;
        final photos = input.photos;
        if (input.freezeReminder == true) {
          await (database.update(database.coffeeLots)
                ..where((l) => l.coffeeId.equals(coffeeId)))
              .write(const CoffeeLotsCompanion(freezeReminder: Value(true)));
        }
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
        if (input.isDecaf || input.shopUrl != null) {
          await setCoffeeExtras(
            coffeeId,
            isDecaf: input.isDecaf,
            shopUrl: input.shopUrl,
          );
        }
        if (photos != null) await _photos.setCoffeePhotos(coffeeId, photos);
        return (id: coffeeId, frozenLabel: frozenLabel);
      });

  int? _percent(int? value, [int max = 100]) {
    if (value != null) RangeError.checkValueInInterval(value, 0, max);
    return value;
  }

  Future<String> _createCoffee(CoffeeEntryInput input) async {
    final cleanName = input.name.trim();
    if (cleanName.isEmpty) throw ArgumentError.value(input.name, 'name');
    validateStockDate(input.roastDate);
    validatePositive(input.initialGrams, 'initialGrams');
    validateCoffeePrice(input.paidPriceCents);
    validateRoastLevel(input.roastLevel);
    validateRestDays(input.restDays);
    final cleanComponents = normalizeCoffeeComponents(input.components);
    if (cleanComponents.any((component) => component.id != null)) {
      throw ArgumentError('New coffee components cannot have existing IDs');
    }

    final coffeeId = _uuid.v4();
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    await database
        .into(database.coffees)
        .insert(
          Coffee(
            id: coffeeId,
            name: cleanName,
            roaster: input.roaster.trim(),
            notes: trimOrNull(input.notes),
            paidPriceCents: input.paidPriceCents,
            roastLevel: input.roastLevel,
            flavorProfile: normalizeFlavorNotes(input.flavorProfile),
            restDays: input.restDays,
            isFavorite: false,
            robustaPercent: _percent(input.robustaPercent),
            decafPercent: _percent(input.decafPercent, 99),
            isDecaf: false,
            createdAtMs: now,
            updatedAtMs: now,
          ),
        );
    await RoasterRegistry(database).linkCoffee(coffeeId, input.roaster);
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
            roastDate: input.roastDate,
            purchasePriceCents: input.paidPriceCents,
            initialGrams: input.initialGrams,
            remainingGrams: input.initialGrams,
            createdAtMs: now,
            updatedAtMs: now,
          ),
        );
    return coffeeId;
  }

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

  @override
  Future<void> editCoffee(CoffeeProfileEdit input) async {
    final id = input.id;
    final inventoryLotId = input.inventoryLotId;
    final createInventoryLot = input.createInventoryLot;
    if (input.name.trim().isEmpty) {
      throw ArgumentError.value(input.name, 'name');
    }
    _profile.checkProfileEdit(input);
    final components = input.components;
    final cleanComponents = components == null
        ? null
        : normalizeCoffeeComponents(components);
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
              robustaPercent: Value.absentIfNull(
                _percent(input.robustaPercent),
              ),
              decafPercent: Value.absentIfNull(
                _percent(input.decafPercent, 99),
              ),
              name: Value(input.name.trim()),
              roaster: Value(input.roaster.trim()),
              notes: Value(trimOrNull(input.notes)),
              paidPriceCents: separate == null
                  ? Value(input.paidPriceCents)
                  : const Value.absent(),
              roastLevel: input.updateRoastLevel
                  ? Value(input.roastLevel)
                  : const Value.absent(),
              flavorProfile: input.updateFlavorProfile
                  ? Value(normalizeFlavorNotes(input.flavorProfile))
                  : const Value.absent(),
              restDays: input.updateRestDays
                  ? Value(input.restDays)
                  : const Value.absent(),
              updatedAtMs: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
            ),
          );
      if (updated == 0) throw StateError('Coffee not found');
      await RoasterRegistry(database).linkCoffee(id, input.roaster);

      if (createInventoryLot) {
        await _profile.createFirstLot(
          id,
          roastDate: input.roastDate,
          grams: input.initialGrams,
        );
      } else if (inventoryLotId != null) {
        await _profile.editSingleLot(
          id,
          inventoryLotId,
          roastDate: input.roastDate,
          initialGrams: input.initialGrams,
          remainingGrams: input.remainingGrams,
          updateRemainingStock: input.updateRemainingStock,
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
            CoffeeLotsCompanion(
              purchasePriceCents: Value(input.paidPriceCents),
            ),
          );
        }
      }
      if (cleanComponents != null) {
        await _replaceCoffeeComponents(id, cleanComponents);
      } else if (input.origin case final origin? when input.updateOrigin) {
        await _profile.saveSingleOrigin(id, origin);
      }
      final freezeReminder = input.freezeReminder;
      final isDecaf = input.isDecaf;
      final photos = input.photos;
      if (freezeReminder != null &&
          (inventoryLotId != null || createInventoryLot)) {
        final lotId =
            inventoryLotId ?? (await _records.coffeeLots(id)).single.id;
        await (database.update(database.coffeeLots)
              ..where((l) => l.coffeeId.equals(id) & l.id.equals(lotId)))
            .write(CoffeeLotsCompanion(freezeReminder: Value(freezeReminder)));
      }
      if (isDecaf != null) {
        await setCoffeeExtras(id, isDecaf: isDecaf, shopUrl: input.shopUrl);
      }
      if (photos != null) await _photos.setCoffeePhotos(id, photos);
    });
  }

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
    // The Beanstats original bag shares its coffee's archive timestamp.
    // Independently retired bags must stay out of subsequent purchases.
    if (!archived && coffee.archivedAtMs != null) {
      final records = database.importRecords;
      final imported = database.selectOnly(records)
        ..addColumns([records.localId])
        ..where(
          records.source.equals('beanstats') & records.kind.equals('bean'),
        );
      await (database.update(database.coffeeLots)..where(
            (lot) =>
                lot.coffeeId.equals(id) &
                lot.coffeeId.isInQuery(imported) &
                lot.archivedAtMs.equals(coffee.archivedAtMs!) &
                (lot.separatePurchase.isNull() |
                    lot.separatePurchase.equals(false)),
          ))
          .write(const CoffeeLotsCompanion(archivedAtMs: Value(null)));
    }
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
  Future<String> createCoffeeFromCard(
    SharedBean bean, {
    List<String>? photos,
  }) async => (await insertCoffee(
    CoffeeEntryInput(
      isDecaf: bean.decaf,
      shopUrl: bean.shopUrl,
      name: bean.name,
      photos: photos,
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
      restDays: bean.restDays,
      notes: bean.importNotes,
      flavorProfile: bean.flavorProfile,
    ),
  )).id;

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

part of 'coffee_repository.dart';

mixin _CoffeeBagWriter {
  AppDatabase get database;
  JournalRecordQueries get _records;
  CoffeeProfileWriter get _profile;
  FreezerRepository get _freezer;

  /// The single query gives the scheduler a consistent view after stock writes and restores.
  Stream<List<(Coffee, CoffeeLot)>> watchFreezeReminders() {
    final lots = database.coffeeLots;
    final coffees = database.coffees;
    final query =
        database.select(lots).join([
          innerJoin(coffees, coffees.id.equalsExp(lots.coffeeId)),
        ])..where(
          lots.freezeReminder.equals(true) &
              lots.archivedAtMs.isNull() &
              coffees.archivedAtMs.isNull(),
        );
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          if (row.readTable(lots) case final lot
              when lot.remainingGrams == null || (unfrozenGrams(lot) ?? 0) > 0)
            (row.readTable(coffees), lot),
      ],
    );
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
    bool? freezeReminder,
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
            (already.freezeReminder == true) == (freezeReminder == true) &&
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
              freezeReminder: freezeReminder,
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
          freezeReminder: Value.absentIfNull(freezeReminder),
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
}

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

  Future<void> muteFreezeReminder(FreezeTarget target) =>
      database.transaction(() async {
        final lot = await _records.coffeeLot(target.lot);
        if (lot == null ||
            lot.coffeeId != target.coffee ||
            lot.freezeReminder != true) {
          return;
        }
        final coffee = await _records.coffee(target.coffee);
        final due = freezeReminderDate(
          DateTime.tryParse(lot.roastDate ?? ''),
          coffee?.restDays,
          pauseDays: lot.frozenPauseDays ?? 0,
        );
        if (due?.millisecondsSinceEpoch != target.due) return;
        await (database.update(
          database.coffeeLots,
        )..where((l) => l.id.equals(target.lot))).write(
          CoffeeLotsCompanion(
            freezeReminder: const Value(false),
            updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
          ),
        );
      });

  Future<void> _checkCuppingReference(String key, String id) async {
    final session = await database
        .customSelect(
          '''
      SELECT s.name, s.created_at_ms FROM cupping_sessions AS s, json_tree(s.draft_json) AS j
      WHERE s.completed_at_ms IS NULL AND j.key = ? AND j.value = ?
      ORDER BY s.created_at_ms DESC LIMIT 1
    ''',
          variables: [Variable.withString(key), Variable.withString(id)],
        )
        .getSingleOrNull();
    if (session != null) {
      throw OpenCuppingException(
        session.read<String>('name'),
        session.read<int>('created_at_ms'),
      );
    }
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
        await _checkCuppingReference('lotId', current.id);
        final used = await database.customSelect(
          '''
      SELECT 1 FROM brews WHERE lot_id = ?
      UNION ALL SELECT 1 FROM stock_adjustments WHERE lot_id = ? OR blend_lot_id = ?
      UNION ALL SELECT 1 FROM frozen_portions WHERE lot_id = ?
      LIMIT 1
    ''',
          variables: List.filled(4, Variable.withString(current.id)),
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
    // Compare the original request before any reactivation or stock change.
    // Later edits and thaws cannot reconstruct the initial freezing decision.
    String? requestHash;
    if (previous == null) {
      final request = jsonEncode([
        coffeeId,
        roastDate,
        purchaseDate,
        grams,
        priceCents,
        freezeReminder == true,
        reactivate,
        freezeGrams,
        frozenDate,
      ]);
      requestHash = sha256.convert(utf8.encode(request)).toString();
      final already = await _records.coffeeLot(requestId);
      if (already != null) {
        if (already.coffeeId == coffeeId &&
            already.separatePurchase == true &&
            already.purchaseRequestHash == requestHash) {
          return already.id;
        }
        throw StateError('Conflicting purchase');
      }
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
      await database
          .into(database.coffeeLots)
          .insert(
            CoffeeLot(
              id: requestId,
              purchaseRequestHash: requestHash,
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

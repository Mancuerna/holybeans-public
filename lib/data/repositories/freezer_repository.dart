import 'dart:math';

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/catalog_validation.dart';
import 'package:holybeans/data/repositories/frozen_doses.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:uuid/uuid.dart';

/// Freezing, thawing and editing portions within their lot balances.
class FreezerRepository {
  FreezerRepository(this.database);
  final AppDatabase database;
  final Uuid _uuid = const Uuid();
  final Random _labelRandom = Random();
  static const _labelAlphabet = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

  Stream<List<FrozenPortion>> watchFrozenPortions() =>
      (database.select(database.frozenPortions)..orderBy([
            (portion) => OrderingTerm.desc(portion.frozenDate),
            (portion) => OrderingTerm.desc(portion.createdAtMs),
          ]))
          .watch();

  Future<List<FrozenPortion>> frozenPortionsForLot(String lotId) =>
      (database.select(database.frozenPortions)
            ..where((portion) => portion.lotId.equals(lotId))
            ..orderBy([(portion) => OrderingTerm.asc(portion.createdAtMs)]))
          .get();

  /// Moves [grams] of unfrozen coffee from [lotId] into a new frozen portion
  /// and returns its ID. The lot must have a known balance that covers it.
  Future<String> freezeCoffee({
    required String lotId,
    required double grams,
    required String frozenDate,
    String? container,
    String? notes,
  }) => database.transaction(() async {
    validatePositiveGrams(grams, 'grams');
    validateStockDate(frozenDate);
    validateFrozenContainer(container);
    final lot = await _requireLot(lotId);
    if (lot.archivedAtMs != null) {
      throw StateError('Archived inventory cannot be frozen');
    }
    final fresh = freshStockGrams(lot);
    if (fresh == null || grams > fresh + stockTolerance) {
      throw StateError('Not enough unfrozen coffee to freeze');
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    await (database.update(
      database.coffeeLots,
    )..where((row) => row.id.equals(lotId))).write(
      CoffeeLotsCompanion(
        remainingGrams: Value(roundStockGrams(lot.remainingGrams! - grams)),
        updatedAtMs: Value(now),
      ),
    );
    final id = _uuid.v4();
    await database
        .into(database.frozenPortions)
        .insert(
          FrozenPortion(
            id: id,
            lotId: lotId,
            label: await _uniqueFrozenLabel(),
            container: container,
            frozenDate: frozenDate,
            initialGrams: grams,
            remainingGrams: grams,
            notes: trimOrNull(notes),
            createdAtMs: now,
            updatedAtMs: now,
          ),
        );
    return id;
  });

  /// Freezes all portions atomically, preserving the original single-portion rules.
  Future<List<String>> freezeCoffeePortions({
    required String lotId,
    required List<double> amounts,
    required String frozenDate,
    String? container,
    String? notes,
  }) {
    final weights = List<double>.of(amounts);
    if (weights.isEmpty || weights.length > 501) {
      throw ArgumentError.value(amounts, 'amounts');
    }
    return database.transaction(() async {
      final ids = <String>[];
      for (final grams in weights) {
        ids.add(
          await freezeCoffee(
            lotId: lotId,
            grams: grams,
            frozenDate: frozenDate,
            container: container,
            notes: notes,
          ),
        );
      }
      return ids;
    });
  }

  /// Returns [grams] of a frozen portion to its lot's unfrozen balance.
  Future<void> thawCoffee(String portionId, double grams) =>
      database.transaction(() async {
        validatePositiveGrams(grams, 'grams');
        final portion = await requirePortion(portionId);
        if (grams > portion.remainingGrams + stockTolerance) {
          throw StateError('Cannot thaw more than the frozen amount');
        }
        final lot = await _requireLot(portion.lotId);
        final now = DateTime.now().millisecondsSinceEpoch;
        final left = roundStockGrams(
          (portion.remainingGrams - grams).clamp(0, double.infinity),
        );
        await (database.update(
          database.frozenPortions,
        )..where((row) => row.id.equals(portionId))).write(
          FrozenPortionsCompanion(
            remainingGrams: Value(left),
            updatedAtMs: Value(now),
            thawedAtMs: Value(left == 0 ? now : null),
          ),
        );
        // Thawing into a lot with no unfrozen coffee left means the coffee
        // now in use sat in the freezer, so its age pauses for that time.
        final fresh = freshStockGrams(lot);
        final frozenOn = DateTime.tryParse(portion.frozenDate);
        final today = DateTime.now();
        final pause =
            fresh != null && fresh <= stockTolerance && frozenOn != null
            ? DateTime.utc(today.year, today.month, today.day)
                  .difference(
                    DateTime.utc(frozenOn.year, frozenOn.month, frozenOn.day),
                  )
                  .inDays
            : null;
        await (database.update(
          database.coffeeLots,
        )..where((row) => row.id.equals(lot.id))).write(
          CoffeeLotsCompanion(
            remainingGrams: Value(
              roundStockGrams((lot.remainingGrams ?? 0) + grams),
            ),
            // Returning coffee to an empty bag must not restart its old alert.
            freezeReminder:
                fresh != null &&
                    fresh <= stockTolerance &&
                    lot.freezeReminder == true
                ? const Value(false)
                : const Value.absent(),
            frozenPauseDays: pause == null || pause < 0
                ? const Value.absent()
                : Value(pause),
            updatedAtMs: Value(now),
          ),
        );
      });

  /// Edits a portion. Changing the frozen weight moves the difference between
  /// the portion and its lot, keeping what was already thawed.
  Future<void> updateFrozenPortion({
    required String id,
    required double initialGrams,
    required String frozenDate,
    String? container,
    String? notes,
  }) => database.transaction(() async {
    validatePositiveGrams(initialGrams, 'initialGrams');
    validateStockDate(frozenDate);
    validateFrozenContainer(container);
    final portion = await requirePortion(id);
    final lot = await _requireLot(portion.lotId);
    final delta = initialGrams - portion.initialGrams;
    final remaining = portion.remainingGrams + delta;
    if (remaining < -stockTolerance) {
      throw StateError('Frozen weight cannot be below the thawed amount');
    }
    if (delta > 0) {
      final fresh = freshStockGrams(lot);
      if (fresh == null || delta > fresh + stockTolerance) {
        throw StateError('Not enough unfrozen coffee to freeze');
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final left = roundStockGrams(remaining.clamp(0, double.infinity));
    await (database.update(
      database.frozenPortions,
    )..where((row) => row.id.equals(id))).write(
      FrozenPortionsCompanion(
        initialGrams: Value(initialGrams),
        remainingGrams: Value(left),
        frozenDate: Value(frozenDate),
        container: Value(container),
        notes: Value(trimOrNull(notes)),
        updatedAtMs: Value(now),
        thawedAtMs: Value(left == 0 ? (portion.thawedAtMs ?? now) : null),
      ),
    );
    if (delta != 0) {
      await (database.update(
        database.coffeeLots,
      )..where((row) => row.id.equals(lot.id))).write(
        CoffeeLotsCompanion(
          remainingGrams: Value(
            roundStockGrams((lot.remainingGrams ?? 0) - delta),
          ),
          updatedAtMs: Value(now),
        ),
      );
    }
  });

  /// Removes a portion recorded by mistake, returning what is still frozen to
  /// the lot's unfrozen balance.
  Future<void> deleteFrozenPortion(String id) => database.transaction(() async {
    final portion = await requirePortion(id);
    final lot = await _requireLot(portion.lotId);
    if (portion.remainingGrams > 0) {
      await (database.update(
        database.coffeeLots,
      )..where((row) => row.id.equals(lot.id))).write(
        CoffeeLotsCompanion(
          remainingGrams: Value(
            roundStockGrams((lot.remainingGrams ?? 0) + portion.remainingGrams),
          ),
          updatedAtMs: Value(DateTime.now().millisecondsSinceEpoch),
        ),
      );
    }
    for (final brew in await brewsUsingPortion(database, portion)) {
      final kept = brew.frozenDoses..remove(id);
      await (database.update(
        database.brews,
      )..where((b) => b.id.equals(brew.id))).write(
        BrewsCompanion(
          frozenPortionId: Value(kept.keys.firstOrNull),
          frozenDoseGrams: Value(kept.values.firstOrNull),
          extraFrozenDosesJson: Value(encodeExtraDoses(kept)),
        ),
      );
    }
    await (database.delete(
      database.frozenPortions,
    )..where((row) => row.id.equals(id))).go();
  });

  Future<String> _uniqueFrozenLabel() async {
    final used = {
      for (final row in await database.select(database.frozenPortions).get())
        row.label,
    };
    while (true) {
      final label = String.fromCharCodes(
        List.generate(
          5,
          (_) => _labelAlphabet.codeUnitAt(
            _labelRandom.nextInt(_labelAlphabet.length),
          ),
        ),
      );
      if (!used.contains(label)) return label;
    }
  }

  Future<CoffeeLot> _requireLot(String id) async {
    final lot = await (database.select(
      database.coffeeLots,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (lot == null) throw StateError('Inventory record not found');
    return lot;
  }

  Future<FrozenPortion> requirePortion(String id) async {
    final portion = await (database.select(
      database.frozenPortions,
    )..where((row) => row.id.equals(id))).getSingleOrNull();
    if (portion == null) throw StateError('Frozen portion not found');
    return portion;
  }
}

import 'dart:math';

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/freezer_repository.dart';
import 'package:holybeans/data/repositories/frozen_doses.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/data/repositories/journal_record_queries.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/domain/frozen_brew.dart';

/// Inventory movements and the stock reviews caused by recorded brews.
class BrewStockLedger {
  BrewStockLedger(this.database, this._freezer, this._records);
  final AppDatabase database;
  final FreezerRepository _freezer;
  final JournalRecordQueries _records;

  /// Fresh stock and dose history after saving; reads do not depend on streams
  /// having delivered the transaction yet.
  Future<StockArchiveSuggestion?> archiveSuggestionForBrew(String brewId) =>
      database.transaction(() async {
        final savedBrew = await _records.brew(brewId);
        if (savedBrew == null) return null;
        final savedCoffee = await _records.coffee(savedBrew.coffeeId);
        if (savedCoffee == null) return null;
        return stockArchiveSuggestion(
          coffee: savedCoffee,
          brew: savedBrew,
          history: await _records.brewsOfCoffee(savedCoffee.id),
          lots: await _records.coffeeLots(savedCoffee.id),
          portions: await database.select(database.frozenPortions).get(),
        );
      });

  Future<void> resolveBrewStockReview(
    String id, {
    required bool deduct,
  }) => database.transaction(() async {
    final row = await _records.brew(id);
    if (row == null) throw StateError('Brew not found');
    if (row.stockReviewPending != true) return;
    if (deduct) {
      final lot = row.lotId == null
          ? null
          : await _records.coffeeLot(row.lotId!);
      if (row.doseGrams == null || lot?.remainingGrams == null) {
        throw StateError('Unknown dose or inventory');
      }
      await changeBrewStock(row, consume: true);
    } else if (row.frozenPortionId != null) {
      // Accepting a manually corrected balance must still produce a
      // restorable backup: all attributed frozen doses must fit the portion.
      for (final entry in row.frozenDoses.entries) {
        final portion = await _freezer.requirePortion(entry.key);
        final used = await attributedGrams(database, portion) + entry.value;
        if (used + portion.remainingGrams >
            portion.initialGrams + stockTolerance) {
          throw StateError('Frozen balance does not include this dose');
        }
      }
    }
    await (database.update(
      database.brews,
    )..where((b) => b.id.equals(id))).write(
      BrewsCompanion(
        stockReviewPending: const Value(false),
        updatedAtMs: Value(DateTime.now().toUtc().millisecondsSinceEpoch),
      ),
    );
  });

  /// Returns the signed balance across known active lots, or null if any lot
  /// has unknown stock (or no active inventory has been recorded).
  Future<double?> coffeeStockBalance(String coffeeId) async {
    return coffeeStockBalanceForActiveLots(coffeeId);
  }

  Future<double?> coffeeStockBalanceForActiveLots(String coffeeId) async {
    final lots = await _records.coffeeLots(coffeeId);
    if (lots.isEmpty || lots.any((lot) => lot.remainingGrams == null)) {
      return null;
    }
    return lots.fold<double>(
      0,
      (sum, lot) => sum + lot.remainingGrams! - (lot.overdrawGrams ?? 0),
    );
  }

  Future<BrewStockReturn> brewStockReturn(Brew brew) async {
    final dose = brew.lotId == null ? 0.0 : brew.doseGrams ?? 0.0;
    final portions = <FrozenReturn>[];
    var fresh = dose;
    for (final entry in brew.frozenDoses.entries) {
      final portion = await (database.select(
        database.frozenPortions,
      )..where((row) => row.id.equals(entry.key))).getSingleOrNull();
      if (portion == null || portion.lotId != brew.lotId) continue;
      portions.add((id: portion.id, label: portion.label, grams: entry.value));
      fresh -= entry.value;
    }
    return BrewStockReturn(
      availableGrams: fresh < stockTolerance ? 0 : fresh,
      portions: portions,
    );
  }

  /// Within the brew transaction, compute the net movements before touching
  /// any balance. Old overdrafts need not be paid off to use frozen coffee,
  /// but a frozen brew cannot increase them.
  Future<Map<String, double>> saveBrewStock(
    Brew? previous, {
    required String? lotId,
    required double? doseGrams,
    required FrozenBrewSource? frozenSource,
    required BrewDoseSource? correction,
  }) async {
    final old = previous?.frozenDoses ?? <String, double>{};
    final next = <String, double>{};
    final dose = doseGrams ?? 0.0;
    final sameLot = previous != null && previous.lotId == lotId;
    final changes = _doseChanges(previous, lotId: lotId, doseGrams: doseGrams);
    final frozenChanges = <String, double>{};
    if (previous != null && brewAdjustsStock(previous)) {
      frozenChanges.addAll(old);
    }

    if (correction != null) {
      if (previous == null ||
          frozenSource != null ||
          lotId == null ||
          (correction.portionId != null && doseGrams == null)) {
        throw ArgumentError('Invalid dose source correction');
      }
      if (correction.portionId case final id?) {
        if ((await _freezer.requirePortion(id)).lotId != lotId) {
          throw ArgumentError('Frozen portion does not belong to selected lot');
        }
        next[id] = dose;
      }
    } else if (sameLot) {
      var left = dose;
      for (final entry in old.entries) {
        if (left <= stockTolerance) break;
        next[entry.key] = min(left, entry.value);
        left -= entry.value;
      }
    }
    if (previous != null && !brewAdjustsStock(previous)) return old;
    for (final entry in next.entries) {
      frozenChanges[entry.key] = (frozenChanges[entry.key] ?? 0) - entry.value;
    }

    final thaw = <String, double>{};
    if (frozenSource != null) {
      if (lotId == null ||
          doseGrams == null ||
          frozenSource.lotId != lotId ||
          frozenSource.additional.containsKey(frozenSource.portionId) ||
          (previous != null &&
              (!sameLot || old.isEmpty || dose <= previous.doseGrams!))) {
        throw ArgumentError('Invalid frozen brew source');
      }
      thaw[frozenSource.portionId] = frozenSource.grams;
      thaw.addAll(frozenSource.additional);
      var left = dose - (previous?.doseGrams ?? 0);
      for (final entry in thaw.entries) {
        validatePositiveGrams(entry.value, 'grams');
        final portion = await _freezer.requirePortion(entry.key);
        if (portion.lotId != lotId) {
          throw ArgumentError('Frozen portion does not belong to selected lot');
        }
        if (entry.value > portion.remainingGrams + stockTolerance) {
          throw InsufficientBrewStock();
        }
        // A single deliberate thaw can exceed the final dose. Its unused
        // remainder becomes unfrozen stock as in earlier journals.
        if (thaw.length > 1 && entry.value > left + stockTolerance) {
          throw ArgumentError('Frozen contributions exceed dose');
        }
        next[entry.key] = (next[entry.key] ?? 0) + min(left, entry.value);
        left -= entry.value;
      }
    }

    if (lotId != null &&
        (old.isNotEmpty || next.isNotEmpty || correction != null)) {
      final previousFresh = sameLot
          ? (previous.doseGrams ?? 0) - old.values.fold(0.0, (a, b) => a + b)
          : 0.0;
      final needed =
          dose - next.values.fold(0.0, (a, b) => a + b) - previousFresh;
      if (needed > stockTolerance) {
        final lot = await _records.coffeeLot(lotId);
        if (lot == null ||
            needed > (freshStockGrams(lot) ?? 0) + stockTolerance) {
          throw InsufficientBrewStock();
        }
      }
    }

    for (final entry in thaw.entries) {
      await _freezer.thawCoffee(entry.key, entry.value);
    }
    await _adjustFrozenStock(frozenChanges, changes);
    await _applyStockChanges(changes);
    return next;
  }

  Future<void> changeBrewStock(Brew brew, {required bool consume}) async {
    if (brew.lotId == null || brew.doseGrams == null) return;
    final changes = {brew.lotId!: consume ? -brew.doseGrams! : brew.doseGrams!};
    await _adjustFrozenStock({
      for (final entry in brew.frozenDoses.entries)
        entry.key: consume ? -entry.value : entry.value,
    }, changes);
    await _applyStockChanges(changes);
  }

  Future<void> _adjustFrozenStock(
    Map<String, double> portions,
    Map<String, double> lots,
  ) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    for (final entry in portions.entries) {
      if (entry.value.abs() < stockTolerance) continue;
      final portion = await _freezer.requirePortion(entry.key);
      final left = roundStockGrams(portion.remainingGrams + entry.value);
      if (left < -stockTolerance ||
          left > portion.initialGrams + stockTolerance) {
        throw StateError('Frozen portion cannot cover this stock adjustment');
      }
      await (database.update(
        database.frozenPortions,
      )..where((row) => row.id.equals(portion.id))).write(
        FrozenPortionsCompanion(
          remainingGrams: Value(left.clamp(0.0, portion.initialGrams)),
          thawedAtMs: Value(left <= 0 ? (portion.thawedAtMs ?? now) : null),
          updatedAtMs: Value(now),
        ),
      );
      if (entry.value > 0) {
        await (database.update(database.coffeeLots)..where(
              (l) => l.id.equals(portion.lotId) & l.archivedAtMs.isNotNull(),
            ))
            .write(const CoffeeLotsCompanion(archivedAtMs: Value(null)));
      }
      lots.update(
        portion.lotId,
        (grams) => grams - entry.value,
        ifAbsent: () => -entry.value,
      );
    }
  }

  /// Grams each lot gets back or gives when a brew is saved: a counted
  /// [previous] version returns its dose, and the new one takes [doseGrams]
  /// from [lotId]. Legacy brews awaiting stock review draw nothing.
  Map<String, double> _doseChanges(
    Brew? previous, {
    required String? lotId,
    required double? doseGrams,
  }) {
    final changes = <String, double>{};
    if (previous != null &&
        brewAdjustsStock(previous) &&
        previous.lotId != null &&
        previous.doseGrams != null) {
      changes.update(
        previous.lotId!,
        (value) => value + previous.doseGrams!,
        ifAbsent: () => previous.doseGrams!,
      );
    }
    if ((previous == null || brewAdjustsStock(previous)) &&
        lotId != null &&
        doseGrams != null) {
      changes.update(
        lotId,
        (value) => value - doseGrams,
        ifAbsent: () => -doseGrams,
      );
    }
    return changes;
  }

  Future<void> _applyStockChanges(Map<String, double> changes) async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    for (final entry in changes.entries) {
      if (entry.value == 0) continue;
      final lot = await (database.select(
        database.coffeeLots,
      )..where((row) => row.id.equals(entry.key))).getSingleOrNull();
      if (lot == null) throw StateError('Lot not found');
      final remaining = lot.remainingGrams;
      if (remaining == null) continue;
      final (nextRemaining, nextOverdraw) = materializeBalance(
        remaining - (lot.overdrawGrams ?? 0) + entry.value,
      );
      await (database.update(
        database.coffeeLots,
      )..where((row) => row.id.equals(entry.key))).write(
        CoffeeLotsCompanion(
          archivedAtMs: entry.value > 0 && nextRemaining > 0
              ? const Value(null)
              : const Value.absent(),
          remainingGrams: Value(nextRemaining),
          overdrawGrams: Value(nextOverdraw),
          updatedAtMs: Value(now),
        ),
      );
    }
  }

  Future<double?> consumedGrams(CoffeeLot lot) async {
    final activeBrews =
        await (database.select(database.brews)..where(
              (brew) =>
                  brew.lotId.equals(lot.id) &
                  (brew.stockReviewPending.isNull() |
                      brew.stockReviewPending.equals(false)),
            ))
            .get();
    var consumed = 0.0;
    for (final brew in activeBrews) {
      final dose = brew.doseGrams;
      if (dose == null || !dose.isFinite || dose < 0) {
        return null;
      }
      consumed += dose;
    }
    return consumed;
  }
}

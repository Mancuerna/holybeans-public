import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/freezer_repository.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/data/repositories/journal_record_queries.dart';
import 'package:holybeans/domain/freeze_plan.dart';
import 'package:holybeans/domain/frozen_brew.dart';

/// The base is already covered by the requested thaw, an existing brew or the
/// unfrozen part of a direct brew. Available portions exclude any reserved grams.
typedef DoseGap = ({
  double base,
  double needed,
  double fresh,
  List<FrozenPortion> portions,
});

class DoseCompletion {
  const DoseCompletion({this.frozen = const {}, this.fresh = 0})
    : adjust = false;
  const DoseCompletion.adjust() : frozen = const {}, fresh = 0, adjust = true;

  final Map<String, double> frozen;
  final double fresh;
  final bool adjust;
}

typedef ChooseFrozen = Future<DoseCompletion?> Function(DoseGap gap);

/// Null cancels the save. A resolution without a frozen source uses fresh stock.
typedef ResolvedDose = ({FrozenBrewSource? source});

class BrewDoseResolver {
  const BrewDoseResolver(this.records, this.freezer);

  final JournalRecordQueries records;
  final FreezerRepository freezer;

  Future<ResolvedDose?> resolve({
    required String coffeeId,
    required String? lotId,
    required double? grams,
    required FrozenBrewSource? source,
    required Brew? existing,
    required ChooseFrozen? choose,
    required void Function(double) adjust,
    required bool Function() current,
  }) async {
    final editingFrozen =
        existing?.frozenPortionId != null && existing?.lotId == lotId;
    final direct = existing == null && source == null;
    if (lotId == null ||
        grams == null ||
        (!direct && !editingFrozen && source == null)) {
      return (source: source);
    }
    var base = source?.grams ?? existing?.doseGrams ?? 0.0;
    if (grams <= base + stockTolerance) return (source: source);
    if (choose == null) return direct ? (source: null) : null;

    final lot = await records.coffeeLot(lotId);
    if (!current() || lot == null || lot.coffeeId != coffeeId) return null;
    final fresh = freshStockGrams(lot);
    if (direct) {
      if (frozenGramsNeeded(grams, fresh) <= stockTolerance) {
        return (source: null);
      }
      base = fresh!;
    }
    final rows = await freezer.frozenPortionsForLot(lotId);
    if (!current()) return null;
    final portions = <FrozenPortion>[];
    for (final p in rows) {
      final left = p.remainingGrams - (p.id == source?.portionId ? base : 0);
      if (left > stockTolerance) portions.add(p.copyWith(remainingGrams: left));
    }
    if (direct && portions.isEmpty) return (source: null);
    final gap = (
      base: base,
      needed: grams - base,
      fresh: direct ? 0.0 : fresh ?? 0.0,
      portions: portions,
    );
    final chosen = await choose(gap);
    if (!current() || chosen == null) return null;
    if (chosen.adjust) {
      if (base > 0) adjust(base);
      return null;
    }

    // Never implicitly fill a partial or stale selection with unfrozen coffee.
    final selected = <String, double>{
      if (source != null) source.portionId: source.grams,
    };
    var left = gap.needed - chosen.fresh;
    if (!chosen.fresh.isFinite ||
        chosen.fresh < 0 ||
        chosen.fresh > gap.fresh + stockTolerance) {
      return null;
    }
    for (final entry in chosen.frozen.entries) {
      final portion = portions.where((p) => p.id == entry.key).firstOrNull;
      if (portion == null ||
          !entry.value.isFinite ||
          entry.value <= 0 ||
          entry.value > portion.remainingGrams + stockTolerance) {
        return null;
      }
      selected[entry.key] = (selected[entry.key] ?? 0) + entry.value;
      left -= entry.value;
    }
    if (left.abs() > stockTolerance) return null;
    if (selected.isEmpty) return (source: null);
    final first = selected.keys.first;
    return (
      source: FrozenBrewSource(
        portionId: first,
        lotId: lotId,
        grams: selected.remove(first)!,
        additional: selected,
      ),
    );
  }
}

import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/freezer_repository.dart';
import 'package:holybeans/data/repositories/journal_record_queries.dart';
import 'package:holybeans/domain/freeze_plan.dart';
import 'package:holybeans/domain/frozen_brew.dart';

typedef ChooseFrozen = Future<FrozenPortion?> Function(
  List<FrozenPortion>,
  double,
);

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
    required ChooseFrozen? choose,
    required bool Function() current,
  }) async {
    if (source != null || lotId == null || choose == null) {
      return (source: source);
    }
    final lot = await records.coffeeLot(lotId);
    if (!current() || lot == null || lot.coffeeId != coffeeId) return null;
    final remaining = lot.remainingGrams;
    final needed = frozenGramsNeeded(
      grams,
      remaining == null ? null : remaining - (lot.overdrawGrams ?? 0),
    );
    if (needed <= 0.000001) return (source: null);
    final portions = (await freezer.frozenPortionsForLot(lotId))
        .where((p) => p.remainingGrams > 0)
        .toList();
    if (!current()) return null;
    if (portions.isEmpty) return (source: null);
    final chosen = await choose(portions, needed);
    if (!current() || chosen == null || chosen.lotId != lotId) return null;
    return (
      source: FrozenBrewSource(
        portionId: chosen.id,
        lotId: lotId,
        grams: needed,
      ),
    );
  }
}

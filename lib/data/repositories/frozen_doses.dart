import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';

/// The first contribution stays in the original indexed columns. Preserve
/// selection order so that reducing a dose returns the last additions first.
extension FrozenDoses on Brew {
  Map<String, double> get frozenDoses {
    final id = frozenPortionId;
    final grams = frozenDoseGrams;
    final extra = extraFrozenDosesJson;
    if (id == null && grams == null && extra == null) return {};
    if (id == null || grams == null || !grams.isFinite || grams <= 0) {
      throw const FormatException('Invalid primary frozen dose');
    }
    final result = {id: grams};
    if (extra != null) {
      final rows = jsonDecode(extra);
      if (rows is! List || rows.isEmpty) {
        throw const FormatException('Invalid additional frozen doses');
      }
      for (final row in rows) {
        if (row case [final String key, final num amount]
            when !result.containsKey(key) && amount.isFinite && amount > 0) {
          result[key] = amount.toDouble();
        } else {
          throw const FormatException('Invalid frozen contribution');
        }
      }
    }
    return result;
  }
}

String? encodeExtraDoses(Map<String, double> doses) => doses.length < 2
    ? null
    : jsonEncode([
        for (final entry in doses.entries.skip(1)) [entry.key, entry.value],
      ]);

Future<List<Brew>> brewsUsingPortion(
  AppDatabase db,
  FrozenPortion portion,
) async {
  final rows =
      await (db.select(db.brews)..where(
            (b) =>
                b.frozenPortionId.equals(portion.id) |
                (b.lotId.equals(portion.lotId) &
                    b.extraFrozenDosesJson.isNotNull()),
          ))
          .get();
  return rows.where((b) => b.frozenDoses.containsKey(portion.id)).toList();
}

Future<double> attributedGrams(AppDatabase db, FrozenPortion portion) async =>
    (await brewsUsingPortion(db, portion))
        .where((b) => b.stockReviewPending != true)
        .fold<double>(0, (sum, b) => sum + b.frozenDoses[portion.id]!);

import 'package:holybeans/domain/water_chemistry.dart';

/// A stock refers to a particular solid. Hydrated and anhydrous calcium
/// chloride cannot share a bottle. Other salts have a single supported form.
typedef StockKey = ({WaterSalt salt, CalciumForm calcium});

StockKey stockKey(WaterSalt salt, CalciumForm calcium) => (
  salt: salt,
  calcium: salt == WaterSalt.calciumChloride ? calcium : CalciumForm.dihydrate,
);

enum StockUnit { grams, millilitres }

class WaterStock {
  WaterStock({
    required this.key,
    required this.saltGrams,
    required this.total,
    required this.unit,
  }) {
    if (!saltGrams.isFinite ||
        saltGrams <= 0 ||
        !total.isFinite ||
        total <= 0 ||
        total > 100000 ||
        saltGrams >= total ||
        saltGrams / total < 1e-9 ||
        (key.salt == WaterSalt.gypsum && saltGrams / total > .002)) {
      throw const FormatException('Invalid stock concentration');
    }
  }

  factory WaterStock.fromJson(Object? json) {
    if (json case {
      'salt': final String salt,
      'calcium': final String calcium,
      'grams': final num grams,
      'total': final num total,
      'unit': final String unit,
    }) {
      try {
        return WaterStock(
          key: stockKey(
            WaterSalt.values.byName(salt),
            CalciumForm.values.byName(calcium),
          ),
          saltGrams: grams.toDouble(),
          total: total.toDouble(),
          unit: StockUnit.values.byName(unit),
        );
      } on ArgumentError {
        throw const FormatException('Unknown stock type');
      }
    }
    throw const FormatException('Invalid stock');
  }

  final StockKey key;
  final double saltGrams;

  /// Final mass OR final volume, including the dissolved solid.
  final double total;
  final StockUnit unit;

  double dose(double dryGrams) => dryGrams * total / saltGrams;

  Map<String, Object> toJson() => {
    'salt': key.salt.name,
    'calcium': key.calcium.name,
    'grams': saltGrams,
    'total': total,
    'unit': unit.name,
  };
}

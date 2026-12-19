/// Coffee to thaw when a brew is saved, never when its form is opened.
/// On a dose increase only newly selected grams are thawed.
class FrozenBrewSource {
  const FrozenBrewSource({
    required this.portionId,
    required this.lotId,
    required this.grams,
    this.additional = const {},
  });

  final String portionId;
  final String lotId;
  final double grams;
  final Map<String, double> additional;
}

/// Explicit replacement for an edited brew. A null portion uses available coffee.
typedef BrewDoseSource = ({String? portionId});

typedef FrozenReturn = ({String id, String label, double grams});

/// Where deleting a brew returns its recorded dose.
class BrewStockReturn {
  const BrewStockReturn({required this.availableGrams, required this.portions});

  final double availableGrams;
  final List<FrozenReturn> portions;
  double get frozenGrams => portions.fold(0.0, (sum, p) => sum + p.grams);
}

/// Stock changed after selection or the proposed dose exceeds this bag.
class InsufficientBrewStock extends StateError {
  InsufficientBrewStock() : super('Insufficient stock for this dose');
}

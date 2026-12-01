import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/stats_inputs.dart';
import 'package:holybeans/domain/brew_stats.dart' as rules;
import 'package:holybeans/domain/freshness.dart';

export 'package:holybeans/domain/brew_stats.dart'
    hide brewCost, brewsPerDay, pricePerKgByCoffee;

Map<String, double> pricePerKgByCoffee(
  List<Coffee> coffees,
  List<CoffeeLot> lots,
) {
  final legacy = lots.where((lot) => lot.separatePurchase != true).toList();
  final historical = rules.pricePerKgByCoffee(
    coffees.map(statsCoffee).toList(),
    legacy.map(statsLot).toList(),
  );
  final byLot = <String, double?>{};
  final paid = <String, int?>{};
  final cost = <String, double>{};
  final weight = <String, double>{};
  final owners = {for (final c in coffees) c.id: c};
  final legacyCount = <String, int>{};
  for (final l in legacy) {
    legacyCount.update(l.coffeeId, (n) => n + 1, ifAbsent: () => 1);
  }
  for (final lot in lots) {
    final coffee = owners[lot.coffeeId];
    if (coffee == null || coffee.mixedAtMs != null) continue;
    final grams = lot.initialGrams;
    final cents = lot.separatePurchase == true
        ? lot.purchasePriceCents
        : legacyCount[coffee.id] == 1
        ? lot.purchasePriceCents ?? coffee.paidPriceCents
        : null;
    if (grams == null || grams.isFinite && grams > 0) {
      paid[lot.id] = cents != null && cents >= 0 ? cents : null;
    }
    final rate =
        lot.separatePurchase == true ||
            cents != null && legacyCount[coffee.id] == 1
        ? rules.pricePerKgFor(paidPriceCents: cents, initialGrams: grams)
        : historical[coffee.id];
    byLot[lot.id] = rate;
    if (rate == null || grams == null || grams <= 0 || !grams.isFinite) {
      continue;
    }
    weight.update(coffee.id, (w) => w + grams, ifAbsent: () => grams);
    cost.update(
      coffee.id,
      (c) => c + grams * rate,
      ifAbsent: () => grams * rate,
    );
  }
  return rules.BagPrices(
    {
      for (final entry in weight.entries)
        entry.key: cost[entry.key]! / entry.value,
    },
    byLot,
    historical,
    paid,
  );
}

double? brewCost(Brew brew, Map<String, double> pricePerKg) => rules.brewCost(
  brew.coffeeId,
  brew.doseGrams,
  pricePerKg,
  lotId: brew.lotId,
);

Map<DateTime, int> brewsPerDay(Iterable<Brew> brews) =>
    rules.brewsPerDay(brews.map((brew) => brew.brewedAtMs));

rules.BrewStats brewStatsFromRows({
  required List<Brew> brews,
  required List<Coffee> coffees,
  required List<CoffeeComponent> components,
  required BrewStyle Function(Brew brew) styleOf,
  required rules.StatsRange range,
  required DateTime now,
  required String languageCode,
  Map<String, double> pricePerKg = const {},
}) => rules.BrewStats.compute(
  brews: [for (final brew in brews) statsBrew(brew, style: styleOf(brew))],
  coffees: coffees.map(statsCoffee).toList(),
  components: components.map(statsComponent).toList(),
  range: range,
  now: now,
  languageCode: languageCode,
  pricePerKg: pricePerKg,
);

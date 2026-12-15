import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/stats_insights.dart';
import 'package:holybeans/domain/coffee_year.dart';
import 'package:holybeans/domain/coffee_year_costs.dart';

typedef YearReviewRequest = ({
  int year,
  DateTime now,
  List<Brew> brews,
  List<Coffee> coffees,
  List<CoffeeComponent> components,
  List<BrewMethod> methods,
  List<CoffeeLot> lots,
});

CoffeeYear prepareYearReview(YearReviewRequest request) =>
    coffeeYearFromJournal(
      year: request.year,
      now: request.now,
      brews: request.brews,
      coffees: request.coffees,
      components: request.components,
      methods: request.methods,
      lots: request.lots,
    );

CoffeeYear coffeeYearFromJournal({
  required int year,
  required DateTime now,
  required List<Brew> brews,
  required List<Coffee> coffees,
  required List<CoffeeComponent> components,
  required List<BrewMethod> methods,
  List<CoffeeLot> lots = const [],
}) {
  final prices = pricePerKgByCoffee(coffees, lots);
  final blends = {
    for (final c in coffees)
      if (c.mixedAtMs != null) c.id,
  };
  return CoffeeYear(
    year: year,
    now: now,
    brews: [
      for (final brew in brews)
        (
          id: brew.id,
          coffeeId: brew.coffeeId,
          methodId: brew.methodId,
          methodName: brew.methodName,
          doseGrams: brew.doseGrams,
          rating: brew.rating,
          brewedAtMs: brew.brewedAtMs,
        ),
    ],
    coffees: [
      for (final coffee in coffees)
        (id: coffee.id, name: coffee.name, roaster: coffee.roaster),
    ],
    components: [
      for (final component in components)
        (coffeeId: component.coffeeId, country: component.country),
    ],
    methods: [for (final method in methods) (id: method.id, name: method.name)],
    pricePerKg: prices,
    brewLots: {for (final brew in brews) brew.id: brew.lotId},
    purchases: yearPurchases(
      lots.where((l) => !blends.contains(l.coffeeId)).toList(),
      prices,
    ),
  );
}

List<YearPurchase> yearPurchases(
  List<CoffeeLot> lots,
  Map<String, double> prices,
) => [
  for (final lot in lots)
    if (lot.initialGrams != 0)
      (
        coffeeId: lot.coffeeId,
        atMs: purchaseDate(lot).millisecondsSinceEpoch,
        grams: lot.initialGrams,
        euros: switch ((
          prices is BagPrices ? prices.paidCents[lot.id] : null,
          sourcePrice(prices, lot.coffeeId, lot.id),
          lot.initialGrams,
        )) {
          (final cents?, _, _) => cents / 100,
          (_, final rate?, final grams?) => rate * grams / 1000,
          _ => null,
        },
        estimatedDate: DateTime.tryParse(lot.purchaseDate ?? '') == null,
      ),
];

Iterable<int> yearJournalDates(List<Brew> brews, List<CoffeeLot> lots) => [
  for (final brew in brews) brew.brewedAtMs,
  for (final lot in lots)
    if (lot.initialGrams != 0) purchaseDate(lot).millisecondsSinceEpoch,
];

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/domain/coffee_year.dart';
import 'package:holybeans/ui/stats/stats_data.dart';
import 'package:holybeans/ui/stats/stats_view_model.dart';
import 'package:holybeans/ui/year_review/year_review_data.dart';
import 'package:holybeans/ui/year_review/year_review_stories.dart';

import 'helpers/year_fixture.dart';

void main() {
  final now = DateTime(2026, 12, 20);
  final coffees = [yearCoffee('a'), yearCoffee('b', roaster: 'Other')];
  CoffeeLot bag(
    String id,
    int? cents, {
    String coffee = 'a',
    double grams = 250,
    String date = '2026-02-01',
  }) => yearLot(id, coffee: coffee, grams: grams, purchased: date).copyWith(
    separatePurchase: const Value(true),
    purchasePriceCents: Value(cents),
  );
  Brew cup(String lot, double rating, {String coffee = 'a'}) => yearBrew(
    lot,
    now,
    coffee: coffee,
    dose: 20,
    rating: rating,
  ).copyWith(lotId: Value(lot));
  final gifts = [
    bag('gift', 0),
    bag('other', 0, coffee: 'b'),
    bag('unknown', null),
  ];
  final freeAndUnknown = [
    cup('gift', 10),
    cup('other', 9, coffee: 'b'),
    cup('unknown', 8),
  ];
  final mixed = [bag('paid', 2000), ...gifts];
  final brews = [cup('paid', 7), ...freeAndUnknown];

  StatsData stats(List<CoffeeLot> lots, List<Brew> rows) => prepareStats((
    brews: rows,
    coffees: coffees,
    lots: lots,
    methods: yearMethods,
    components: yearComponents,
    prices: pricePerKgByCoffee(coffees, lots),
    range: StatsRange.thisYear,
    now: now,
    language: 'en',
    remaining: 0,
    frozen: 0,
  ));

  CoffeeYear review(List<CoffeeLot> lots, List<Brew> rows) =>
      coffeeYearFromJournal(
        year: 2026,
        now: now,
        brews: rows,
        coffees: coffees,
        lots: lots,
        components: yearComponents,
        methods: yearMethods,
      );

  test('mixed bags keep real costs but only paid brews influence value', () {
    final data = stats(mixed, brews);
    expect(data.bought, hasLength(3));
    expect(data.spent, 20);
    expect(data.averagePurchasePricePerKg, 80);
    expect(data.roasterPrices.single.pricePerKg, 80);
    expect(data.roasterPrices.single.bags, 1);
    expect(data.ratedValues.single.costPerCup, 1.6);
    expect(data.bestValues.single.averageRating, 7);
    expect(data.stats.count, 4);
    expect(data.stats.averageRating, 8.5);
    expect(data.stats.costedCount, 3);
    expect(data.stats.coffeeCost, 1.6);
    expect(data.stats.costPerCup, closeTo(1.6 / 3, 1e-10));
  });

  test('gifts alone keep known zero spend without price comparisons', () {
    final data = stats(gifts, freeAndUnknown);
    expect(data.spent, 0);
    expect(data.stats.costedCount, 2);
    expect(data.stats.costPerCup, 0);
    expect(data.averagePurchasePricePerKg, isNull);
    expect(data.roasterPrices, isEmpty);
    expect(data.ratedValues, isEmpty);
    expect(data.bestValues, isEmpty);
    final year = review(gifts, freeAndUnknown);
    expect(year.costs.costedCoffees, 2);
    expect(year.costs.cups, isEmpty);
    expect(year.costs.coffeePrices, isEmpty);
    expect(moneyStoriesFor(year), [YearStory.spending]);
  });

  test('one paid coffee and cup have no extremes, even with gifts', () {
    final year = review([
      ...mixed,
      bag('last year', 100, coffee: 'b', date: '2025-12-31'),
    ], brews);
    expect(year.costs.totalEuros, 20);
    expect(year.costs.monthlyEuros[1], 20);
    expect(year.costs.coffeePrices.single.eurosPerKg, 80);
    expect(year.costs.cups.single.brew.id, 'paid');
    expect(year.costs.costedCups, 3);
    expect(year.rated.first.id, 'gift');
    expect(moneyStoriesFor(year), [YearStory.spending]);
  });

  test(
    'annual prices weight only paid bags in the year, cups use brew dates',
    () {
      final lots = [
        ...mixed,
        bag('second', 1000, grams: 500),
        bag('old', 5000, date: '2025-10-10'),
        bag('another', 1500, coffee: 'b'),
      ];
      final year = review(lots, [...brews, cup('old', 8)]);
      expect(year.costs.coffeePrices.map((p) => p.eurosPerKg), [40, 60]);
      expect(year.costs.cups.map((p) => p.euros), [1.6, 4]);
      expect(year.costs.totalEuros, 45);
      expect(moneyStoriesFor(year), [
        YearStory.expensiveCoffee,
        YearStory.cheapCoffee,
        YearStory.expensiveCup,
        YearStory.cheapCup,
        YearStory.spending,
      ]);
    },
  );
}

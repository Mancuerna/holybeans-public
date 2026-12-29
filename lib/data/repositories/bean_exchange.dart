import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/bean_exchange.dart' as rules;
import 'package:holybeans/domain/bean_exchange.dart' hide existingCoffee;

export 'package:holybeans/domain/bean_exchange.dart' hide existingCoffee;

SharedOrigin sharedOriginFromComponent(CoffeeComponent component) =>
    SharedOrigin(
      country: component.country,
      region: component.region,
      farm: component.farm,
      producer: component.producer,
      variety: component.variety,
      process: component.process,
      altitudeMeters: component.altitudeMeters,
      altitudeMaxMeters: component.altitudeMaxMeters,
      harvest: component.harvest,
    );

SharedBean sharedBeanFromCoffee(
  Coffee coffee,
  List<CoffeeComponent> components,
  List<CoffeeLot> lots, {
  CoffeeLot? selected,
}) {
  final sorted = [...lots]
    ..sort((a, b) => b.createdAtMs.compareTo(a.createdAtMs));
  if (selected != null &&
      (selected.coffeeId != coffee.id ||
          !lots.any((l) => l.id == selected.id))) {
    throw ArgumentError('Bag does not belong to coffee');
  }
  final latest = selected ?? sorted.firstOrNull;
  final independent = latest?.separatePurchase == true;
  final historical = lots.where((l) => l.separatePurchase != true);
  final selectedLegacy = selected != null && !independent;
  final exactPrice = independent
      ? latest!.purchasePriceCents
      : selectedLegacy && historical.length > 1
      ? null
      : coffee.paidPriceCents;
  return SharedBean.fromFacts(
    (
      name: coffee.name,
      roaster: coffee.roaster,
      roastLevel: coffee.roastLevel,
      restDays: coffee.restDays,
      isDecaf: coffee.isDecaf,
      flavorProfile: coffee.flavorProfile,
      shopUrl: coffee.shopUrl,
      paidPriceCents: exactPrice,
    ),
    [
      for (final row in components)
        (position: row.position, origin: sharedOriginFromComponent(row)),
    ],
    [
      for (final row
          in (independent || selectedLegacy ? [latest!] : historical))
        (initialGrams: row.initialGrams, createdAtMs: row.createdAtMs),
    ],
  );
}

Coffee? existingCoffee(SharedBean bean, List<Coffee> coffees) {
  final match = rules.existingCoffee(
    bean,
    coffees.map((row) => (id: row.id, name: row.name, roaster: row.roaster)),
  );
  return match == null ? null : coffees.firstWhere((row) => row.id == match.id);
}

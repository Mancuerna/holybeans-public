part of '../journal_repository.dart';

extension CoffeeOperations on JournalRepository {
  Future<Coffee?> coffee(String id) => records.coffee(id);

  /// Deletes an unused coffee and its inventory, origins and photo references.
  /// Checks all brews again inside the transaction, archived ones included.
  /// Returns photo files no longer referenced by any coffee or brew.
  Future<List<String>> deleteUnusedCoffee(String id) =>
      coffees.deleteUnusedCoffee(id);
  Future<List<CoffeeLot>> coffeeLots(String coffeeId) =>
      records.coffeeLots(coffeeId);
  Future<CoffeeLot?> coffeeLot(String lotId) => records.coffeeLot(lotId);
  Future<List<CoffeeComponent>> coffeeComponents(String coffeeId) =>
      records.coffeeComponents(coffeeId);

  /// Returns the signed balance across known active lots, or null if any lot
  /// has unknown stock (or no active inventory has been recorded).
  Future<double?> coffeeStockBalance(String coffeeId) =>
      stock.coffeeStockBalance(coffeeId);
  Future<void> updateCoffee({
    required String id,
    required String name,
    required String roaster,
    String? notes,
  }) =>
      coffees.updateCoffee(id: id, name: name, roaster: roaster, notes: notes);
  Future<void> setCoffeeArchived(
    String id, {
    required bool archived,
    double? rating,
  }) => coffees.setCoffeeArchived(id, archived: archived, rating: rating);
  Future<void> setCoffeeFavorite(String id, {required bool favorite}) =>
      coffees.setCoffeeFavorite(id, favorite: favorite);
}

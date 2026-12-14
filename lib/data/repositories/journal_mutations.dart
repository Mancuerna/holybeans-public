import 'package:drift/drift.dart' show Value;
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/preferences_row.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/brew_pours.dart';

/// Journal writes used by cards and sheets, without exposing the full facade.
class JournalMutations {
  JournalMutations(this._repository);
  final JournalRepository _repository;

  Future<void> saveCaffeineGoal(int? goal) {
    if (goal != null) RangeError.checkValueInInterval(goal, 1, 9999);
    return _repository.database.savePreferences(
      AppPreferencesCompanion(caffeineGoalMg: Value(goal)),
    );
  }

  Future<({String id, List<Coffee> empty})> createBlend(
    String name,
    Map<String, double> amounts,
  ) => _repository.blends.create(name, amounts);
  Future<void> archiveEmptySources(Map<String, double?> ratings) =>
      _repository.blends.archiveEmpty(ratings);
  Future<void> deleteUnusedBag(CoffeeLot lot) =>
      _repository.coffees.deleteUnusedBag(lot);
  Future<String> saveBag(
    String coffeeId, {
    CoffeeLot? previous,
    required String? roastDate,
    required String? purchaseDate,
    required double? grams,
    required int? priceCents,
    required String requestId,
    bool? freezeReminder,
    bool reactivate = false,
    double? freezeGrams,
    String? frozenDate,
  }) => _repository.coffees.saveBag(
    coffeeId,
    previous: previous,
    roastDate: roastDate,
    purchaseDate: purchaseDate,
    grams: grams,
    priceCents: priceCents,
    requestId: requestId,
    reactivate: reactivate,
    freezeReminder: freezeReminder,
    freezeGrams: freezeGrams,
    frozenDate: frozenDate,
  );
  Future<void> setCoffeeFavorite(String id, {required bool favorite}) =>
      _repository.setCoffeeFavorite(id, favorite: favorite);
  Future<void> setCoffeeArchived(
    String id, {
    required bool archived,
    double? rating,
  }) => _repository.setCoffeeArchived(id, archived: archived, rating: rating);
  Future<List<String>> deleteUnusedCoffee(String id) =>
      _repository.deleteUnusedCoffee(id);
  Future<String> createCoffeeFromCard(
    SharedBean bean, {
    List<String>? photos,
  }) => _repository.createCoffeeFromCard(bean, photos: photos);
  Future<void> setBrewPours(String brewId, BrewPours pours) =>
      _repository.setBrewPours(brewId, pours);
  Future<List<String>> deleteBrew(String id) => _repository.deleteBrew(id);
  Future<void> resolveBrewStockReview(String id, {required bool deduct}) =>
      _repository.resolveBrewStockReview(id, deduct: deduct);
  Future<Brew?> brew(String id) => _repository.brew(id);
}

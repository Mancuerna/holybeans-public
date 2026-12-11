part of '../journal_repository.dart';

extension BrewOperations on JournalRepository {
  Future<void> setBrewArchived(String id, {required bool archived}) =>
      brews.setBrewArchived(id, archived: archived);
  Future<List<String>> deleteBrew(String id) => brews.deleteBrew(id);

  /// Saves how a brew tasted. Scores are 0–5 and compass axes -1..1;
  /// null clears a value.
  Future<void> rateBrew(
    String id, {
    required double? rating,
    required String? notes,
    required BrewTasting tasting,
  }) => brews.rateBrew(id, rating: rating, notes: notes, tasting: tasting);
  Future<Brew?> brew(String id) => records.brew(id);

  /// Every brew of a coffee, archived ones included.
  Future<List<Brew>> brewsOfCoffee(String coffeeId) =>
      records.brewsOfCoffee(coffeeId);

  /// Makes [id] the favourite of its coffee and method, replacing the one
  /// before; [favorite] false unmarks it. Like a coffee's favourite heart,
  /// it is not an edit of the brew.
  Future<void> setBrewFavorite(String id, {required bool favorite}) =>
      brews.setBrewFavorite(id, favorite: favorite);
}

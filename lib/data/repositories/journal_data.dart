import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_overview.dart';
import 'package:holybeans/data/repositories/journal_read_queries.dart';

/// The journal's live data, as the shell receives it from the database.
class JournalData {
  JournalData({
    this.overview,
    this.reads,
    required List<Coffee> coffees,
    required List<Brew> brews,
    required List<CoffeeLot> lots,
    required List<CoffeeComponent> components,
    Map<String, String> covers = const {},
    List<StockAdjustment> adjustments = const [],
    List<MethodTool> tools = const [],
    List<BrewToolSelection> toolSelections = const [],
  }) : coffees = List.unmodifiable(coffees),
       brews = List.unmodifiable(brews),
       lots = List.unmodifiable(lots),
       components = List.unmodifiable(components),
       covers = Map.unmodifiable(covers),
       adjustments = List.unmodifiable(adjustments),
       tools = List.unmodifiable(tools),
       toolSelections = List.unmodifiable(toolSelections);

  final List<MethodTool> tools;
  final List<BrewToolSelection> toolSelections;

  final BrewOverview? overview;
  final JournalReadQueries? reads;

  int brewCount(String coffeeId) =>
      overview?.byCoffee[coffeeId]?.count ??
      (overview == null
          ? brews.where((brew) => brew.coffeeId == coffeeId).length
          : 0);

  Map<String, int> get lastBrewAt {
    if (overview case final summary?) {
      return {
        for (final entry in summary.byCoffee.entries)
          entry.key: entry.value.lastMs,
      };
    }
    final result = <String, int>{};
    for (final brew in brews) {
      final previous = result[brew.coffeeId];
      if (previous == null || brew.brewedAtMs > previous) {
        result[brew.coffeeId] = brew.brewedAtMs;
      }
    }
    return result;
  }

  /// All coffees and a bounded set of brew previews in the live shell.
  /// Standalone snapshots can still supply a complete list.
  final List<Coffee> coffees;
  final List<Brew> brews;
  final List<CoffeeLot> lots;

  /// Shell snapshots carry non-reversed adjustments of active lots. Detail
  /// history is queried separately; standalone snapshots may include it all.
  final List<StockAdjustment> adjustments;
  final List<CoffeeComponent> components;

  /// Cover photo file of each coffee that has photos, by coffee ID.
  final Map<String, String> covers;

  String? coverOf(String coffeeId) => covers[coffeeId];

  // The lists belong to this immutable snapshot. Build only the indexes
  // needed by the tabs that the user actually opens.
  late final _coffeeById = {for (final coffee in coffees) coffee.id: coffee};
  late final _activeLots = _group(
    lots.where((lot) => lot.archivedAtMs == null),
    (lot) => lot.coffeeId,
  );
  late final _origins = _group(components, (row) => row.coffeeId);
  late final _adjustments = _group(adjustments, (row) => row.coffeeId);
  late final _purchases = {
    for (final lot in lots)
      if (lot.separatePurchase == true) lot.coffeeId,
  };

  Coffee? coffeeById(String id) => _coffeeById[id];
  bool hasPurchases(String id) => _purchases.contains(id);
  List<CoffeeLot> activeLotsOf(String coffeeId) =>
      _activeLots[coffeeId] ?? const [];
  List<CoffeeComponent> componentsOf(String coffeeId) =>
      _origins[coffeeId] ?? const [];
  List<StockAdjustment> adjustmentsOf(String coffeeId) =>
      _adjustments[coffeeId] ?? const [];

  static Map<String, List<T>> _group<T>(
    Iterable<T> rows,
    String Function(T) key,
  ) {
    final groups = <String, List<T>>{};
    for (final row in rows) {
      (groups[key(row)] ??= []).add(row);
    }
    return groups.map(
      (id, values) => MapEntry(id, List<T>.unmodifiable(values)),
    );
  }
}

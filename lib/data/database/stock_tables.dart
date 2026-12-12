part of 'app_database.dart';

class StockAdjustments extends Table {
  @ReferenceName('incomingBlendContributions')
  TextColumn get blendLotId => text().nullable().references(CoffeeLots, #id)();
  TextColumn get sourceRoastDate => text().nullable()();
  TextColumn get id => text()();
  TextColumn get operationId => text()();
  TextColumn get coffeeId =>
      text().references(Coffees, #id, onDelete: KeyAction.cascade)();
  TextColumn get lotId =>
      text().references(CoffeeLots, #id, onDelete: KeyAction.cascade)();
  TextColumn get frozenPortionId => text().nullable().references(
    FrozenPortions,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get reason => text()();
  RealColumn get previousGrams => real().nullable()();
  RealColumn get resultingGrams => real()();
  TextColumn get notes => text().nullable()();
  IntColumn get createdAtMs => integer()();
  IntColumn get reversedAtMs => integer().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

extension StockMigration on AppDatabase {
  /// Only a single historical lot can inherit the exact purchase amount.
  /// The original coffee value remains the basis for unattributed older brews.
  Future<void> backfillBagPrices() => customStatement('''
    UPDATE coffee_lots SET purchase_price_cents = (
      SELECT paid_price_cents FROM coffees WHERE coffees.id = coffee_lots.coffee_id
    ) WHERE coffee_id IN (
      SELECT coffee_id FROM coffee_lots GROUP BY coffee_id HAVING COUNT(*) = 1
    ) AND EXISTS (
      SELECT 1 FROM coffees WHERE coffees.id = coffee_lots.coffee_id AND paid_price_cents >= 0
    )
  ''');
}

part of 'app_database.dart';

class MaintenanceReminders extends Table {
  TextColumn get id => text()();
  TextColumn get methodId =>
      text().references(BrewMethods, #id, onDelete: KeyAction.restrict)();
  TextColumn get name => text()();
  IntColumn get brewInterval => integer().nullable()();
  IntColumn get dayInterval => integer().nullable()();
  IntColumn get brewWarning => integer()();
  IntColumn get dayWarning => integer()();

  /// Null includes the full history, even brews imported later.
  IntColumn get startMs => integer().nullable()();
  IntColumn get createdMs => integer()();
  BoolColumn get enabled => boolean()();

  @override
  Set<Column> get primaryKey => {id};
}

class MaintenanceEvents extends Table {
  TextColumn get id => text()();
  TextColumn get reminderId => text().references(
    MaintenanceReminders,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get timeMs => integer()();
  TextColumn get notes => text()();

  @override
  Set<Column> get primaryKey => {id};
}

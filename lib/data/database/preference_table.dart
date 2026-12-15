part of 'app_database.dart';

class AppPreferences extends Table {
  IntColumn get caffeineGoalMg => integer().nullable()();
  IntColumn get id => integer()();
  TextColumn get shareFieldsJson => text()();

  /// Hidden and repeated brew fields. Older rows contain only a hidden list.
  TextColumn get hiddenBrewFieldsJson => text().nullable()();

  /// Minutes after saving an unrated brew to remind the user to rate it;
  /// null turns the reminder off.
  IntColumn get rateReminderMinutes => integer().nullable()();

  /// Language chosen in Settings (e.g. "es"); null follows the device.
  TextColumn get localeCode => text().nullable()();

  /// When the journal was last saved or shared as a backup.
  IntColumn get lastBackupAtMs => integer().nullable()();

  /// Bluetooth scale the app connects to: its device ID (the address on
  /// Android) and advertised name.
  TextColumn get scaleDeviceId => text().nullable()();
  TextColumn get scaleName => text().nullable()();

  /// Paired scales in most recently used order; null reads the legacy pair.
  TextColumn get scalesJson => text().nullable()();

  /// Sort and display options of the Beans and Brews lists, as JSON.
  TextColumn get listOptionsJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {id};
}

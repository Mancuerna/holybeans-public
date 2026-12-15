import 'dart:math';

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_ratio.dart';
import 'package:uuid/uuid.dart';

enum MaintenanceState { normal, soon, due }

/// The time and usage limits are independent. Whichever is reached first wins.
class MaintenanceProgress {
  MaintenanceProgress(
    this.reminder,
    this.brews,
    this.lastMs,
    int sinceMs,
    DateTime now,
  ) : days = max(
        0,
        _day(now)
            .difference(_day(DateTime.fromMillisecondsSinceEpoch(sinceMs)))
            .inDays,
      );

  final MaintenanceReminder reminder;
  final int brews;
  final int days;
  final int? lastMs;

  // Compare local calendar dates even across daylight saving transitions.
  static DateTime _day(DateTime date) =>
      DateTime.utc(date.year, date.month, date.day);

  double get fraction => max(
    reminder.brewInterval == null ? 0.0 : brews / reminder.brewInterval!,
    reminder.dayInterval == null ? 0.0 : days / reminder.dayInterval!,
  );

  MaintenanceState get state {
    if (fraction >= 1) return MaintenanceState.due;
    if ((reminder.brewInterval != null &&
            brews + reminder.brewWarning >= reminder.brewInterval!) ||
        (reminder.dayInterval != null &&
            days + reminder.dayWarning >= reminder.dayInterval!)) {
      return MaintenanceState.soon;
    }
    return MaintenanceState.normal;
  }

  static int compare(MaintenanceProgress a, MaintenanceProgress b) {
    if (a.reminder.enabled != b.reminder.enabled) {
      return a.reminder.enabled ? -1 : 1;
    }
    final urgency = b.state.index.compareTo(a.state.index);
    if (urgency != 0) return urgency;
    final progress = b.fraction.compareTo(a.fraction);
    return progress != 0
        ? progress
        : a.reminder.name.compareTo(b.reminder.name);
  }
}

bool supportsMaintenance(BrewMethod method) =>
    method.templateType != 'cupping' &&
    isEspressoMethod(category: method.category, methodName: method.name);

bool validInterval(int? interval, int warning) => interval == null
    ? warning == 0
    : interval > 0 && interval <= 999999 && warning >= 0 && warning < interval;

void validateReminder(MaintenanceReminder r) {
  if (r.id.isEmpty ||
      r.name.trim().isEmpty ||
      r.name.length > 120 ||
      (r.brewInterval == null && r.dayInterval == null) ||
      !validInterval(r.brewInterval, r.brewWarning) ||
      !validInterval(r.dayInterval, r.dayWarning) ||
      r.createdMs < 0 ||
      (r.startMs ?? 0) < 0 ||
      max(r.createdMs, r.startMs ?? 0) >
          DateTime.now().millisecondsSinceEpoch) {
    throw const FormatException('Invalid maintenance reminder');
  }
}

void validateMaintenanceEvent(MaintenanceEvent e) {
  if (e.id.isEmpty ||
      e.notes.length > 2000 ||
      e.timeMs < 0 ||
      e.timeMs > DateTime.now().millisecondsSinceEpoch) {
    throw const FormatException('Invalid maintenance event');
  }
}

class MaintenanceRepository {
  MaintenanceRepository(this.database);
  final AppDatabase database;

  Stream<List<MaintenanceProgress>> watch(String methodId, {DateTime? now}) =>
      database
          .customSelect(
            '''
      WITH reminders AS (
        SELECT r.*, MAX(e.time_ms) AS last_ms
        FROM maintenance_reminders r
        LEFT JOIN maintenance_events e ON e.reminder_id = r.id
        WHERE r.method_id = ? GROUP BY r.id
      )
      SELECT r.*, COUNT(b.id) AS uses,
             COALESCE(r.last_ms, r.start_ms, MIN(b.brewed_at_ms), r.created_ms) AS since_ms
      FROM reminders r LEFT JOIN brews b ON b.method_id = r.method_id
        AND (COALESCE(r.last_ms, r.start_ms) IS NULL
             OR b.brewed_at_ms > COALESCE(r.last_ms, r.start_ms))
      GROUP BY r.id
    ''',
            variables: [Variable(methodId)],
            readsFrom: {
              database.maintenanceReminders,
              database.maintenanceEvents,
              database.brews,
            },
          )
          .watch()
          .map((rows) {
            final time = now ?? DateTime.now();
            return [
              for (final row in rows)
                MaintenanceProgress(
                  database.maintenanceReminders.map(row.data),
                  row.read<int>('uses'),
                  row.readNullable<int>('last_ms'),
                  row.read<int>('since_ms'),
                  time,
                ),
            ]..sort(MaintenanceProgress.compare);
          });

  Stream<List<MaintenanceEvent>> history(String methodId) {
    final events = database.maintenanceEvents;
    final reminders = database.maintenanceReminders;
    return (database.select(events).join([
            innerJoin(
              reminders,
              reminders.id.equalsExp(events.reminderId),
              useColumns: false,
            ),
          ])
          ..where(reminders.methodId.equals(methodId))
          ..orderBy([OrderingTerm.desc(events.timeMs)]))
        .watch()
        .map((rows) => rows.map((row) => row.readTable(events)).toList());
  }

  Future<String> save(MaintenanceReminder reminder) => database.transaction(
    () async {
      final method = await (database.select(
        database.brewMethods,
      )..where((m) => m.id.equals(reminder.methodId))).getSingle();
      if (!supportsMaintenance(method)) {
        throw ArgumentError('Expected espresso method');
      }
      final adding = reminder.id.isEmpty;
      final row = adding ? reminder.copyWith(id: const Uuid().v4()) : reminder;
      validateReminder(row);
      if (adding) {
        await database.into(database.maintenanceReminders).insert(row);
      } else {
        final updated =
            await (database.update(database.maintenanceReminders)..where(
                  (r) => r.id.equals(row.id) & r.methodId.equals(row.methodId),
                ))
                .write(row);
        if (updated == 0) throw StateError('Reminder not found');
      }
      return row.id;
    },
  );

  Future<void> delete(String id) => (database.delete(
    database.maintenanceReminders,
  )..where((r) => r.id.equals(id))).go();

  Future<void> record(MaintenanceEvent event) async {
    final adding = event.id.isEmpty;
    final row = adding ? event.copyWith(id: const Uuid().v4()) : event;
    validateMaintenanceEvent(row);
    if (adding) {
      await database.into(database.maintenanceEvents).insert(row);
    } else {
      final updated =
          await (database.update(database.maintenanceEvents)..where(
                (e) =>
                    e.id.equals(row.id) & e.reminderId.equals(row.reminderId),
              ))
              .write(row);
      if (updated == 0) throw StateError('Maintenance event not found');
    }
  }

  Future<void> deleteEvent(String id) => (database.delete(
    database.maintenanceEvents,
  )..where((e) => e.id.equals(id))).go();
}

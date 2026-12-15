part of '../journal_backup.dart';

class _MaintenanceBackup {
  _MaintenanceBackup(Map<String, dynamic> data)
    : reminders = data.containsKey('maintenanceReminders')
          ? _decode(data, 'maintenanceReminders', MaintenanceReminder.fromJson)
          : [],
      events = data.containsKey('maintenanceEvents')
          ? _decode(data, 'maintenanceEvents', MaintenanceEvent.fromJson)
          : [];

  final List<MaintenanceReminder> reminders;
  final List<MaintenanceEvent> events;

  void validate(Map<String, BrewMethod> methods) {
    _ensureUnique(reminders.map((r) => r.id), 'maintenance reminder');
    _ensureUnique(events.map((e) => e.id), 'maintenance event');
    final ids = reminders.map((r) => r.id).toSet();
    for (final r in reminders) {
      // The method may have changed category since the reminder was set.
      if (!methods.containsKey(r.methodId)) {
        throw const FormatException('Missing maintenance method');
      }
      validateReminder(r);
    }
    for (final e in events) {
      if (!ids.contains(e.reminderId)) {
        throw const FormatException('Missing maintenance reminder');
      }
      validateMaintenanceEvent(e);
    }
  }
}

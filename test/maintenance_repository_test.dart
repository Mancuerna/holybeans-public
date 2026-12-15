import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/repositories/maintenance_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';

import 'helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late MaintenanceRepository maintenance;
  late String method;
  late String bean;
  late MaintenanceReminder reminder;
  final today = DateTime(2025, 3, 31);
  int date(int day) => DateTime(2025, 3, day).millisecondsSinceEpoch;

  setUp(() async {
    db = memoryDatabase();
    repo = JournalRepository(db);
    maintenance = repo.maintenance;
    method = await repo.createMethod(name: 'Bambino', category: 'espresso');
    bean = await repo.createCoffee(name: 'C', roaster: 'R');
    reminder = MaintenanceReminder(
      id: '',
      methodId: method,
      name: 'Clean',
      brewInterval: 3,
      dayInterval: 7,
      brewWarning: 1,
      dayWarning: 1,
      createdMs: date(30),
      enabled: true,
    );
  });
  tearDown(() => db.close());

  Future<String> brew(int day) => repo.createBrew(
    coffeeId: bean,
    methodName: 'Bambino',
    methodId: method,
    brewedAt: DateTime(2025, 3, day),
  );
  Future<List<MaintenanceProgress>> read() =>
      maintenance.watch(method, now: today).first;

  test(
    'full history, archives, independent resets and retroactive edits',
    () async {
      final old = await brew(25);
      await repo.setBrewArchived(old, archived: true);
      final recent = await brew(29);
      final id = await maintenance.save(reminder);
      final first = (await read()).single;
      expect(first.brews, 2);
      expect(first.days, 6);
      expect(first.state, MaintenanceState.soon);
      await maintenance.save(reminder.copyWith(name: 'Other'));
      await maintenance.record(
        MaintenanceEvent(
          id: '',
          reminderId: id,
          timeMs: date(27),
          notes: 'Done',
        ),
      );
      final rows = await read();
      expect(rows.first.reminder.name, 'Other');
      expect(rows.last.brews, 1);
      expect(rows.last.days, 4);
      expect(rows.last.state, MaintenanceState.normal);
      await brew(22);
      expect((await read()).first.state, MaintenanceState.due);
      expect((await read()).last.brews, 1);
      final event = (await maintenance.history(method).first).single;
      await maintenance.record(event.copyWith(timeMs: date(30)));
      expect((await read()).last.brews, 0);
      await maintenance.deleteEvent(event.id);
      expect((await read()).last.brews, 3);
      await repo.deleteBrew(recent);
      expect((await read()).last.brews, 2);
      expect((await read()).last.state, MaintenanceState.due);
    },
  );

  test('calendar days and brews can each trigger the first limit', () async {
    await maintenance.save(reminder.copyWith(startMs: const Value(0)));
    expect((await read()).single.state, MaintenanceState.due);
    await maintenance.save(
      MaintenanceReminder(
        id: '',
        name: 'Brews',
        methodId: method,
        brewInterval: 1,
        brewWarning: 0,
        dayWarning: 0,
        createdMs: date(30),
        startMs: date(27),
        enabled: true,
      ),
    );
    await brew(26);
    expect((await read()).last.state, MaintenanceState.normal);
    await brew(28);
    expect((await read()).last.state, MaintenanceState.due);
    final filter = await repo.createMethod(name: 'V60', category: 'pourover');
    await expectLater(
      maintenance.save(reminder.copyWith(methodId: filter)),
      throwsArgumentError,
    );
    await expectLater(
      maintenance.save(reminder.copyWith(brewWarning: 3)),
      throwsFormatException,
    );
  });

  test(
    'day-only reminders follow calendar days and edits preserve other rules',
    () async {
      final dayOnly = reminder.copyWith(
        brewInterval: const Value(null),
        brewWarning: 0,
        dayInterval: const Value(2),
        startMs: Value(date(29)),
      );
      final id = await maintenance.save(dayOnly);
      await maintenance.save(
        reminder.copyWith(name: 'Other', startMs: Value(date(30))),
      );
      final rows = await read();
      expect(rows.first.days, 2);
      expect(rows.first.state, MaintenanceState.due);
      await maintenance.save(rows.first.reminder.copyWith(enabled: false));
      expect((await read()).last.reminder.id, id);
      await maintenance.save(
        dayOnly.copyWith(id: id, dayInterval: const Value(3)),
      );
      expect((await read()).first.state, MaintenanceState.soon);
      expect((await read()).last.reminder.name, 'Other');
    },
  );

  test('a brew moved between machines changes both counts', () async {
    final second = await repo.createMethod(
      name: 'Second',
      category: 'espresso',
    );
    await maintenance.save(reminder);
    await maintenance.save(reminder.copyWith(methodId: second));
    final id = await brew(28);
    expect((await read()).single.brews, 1);
    await repo.saveBrew(
      id: id,
      coffeeId: bean,
      methodId: second,
      methodName: 'Second',
    );
    expect((await read()).single.brews, 0);
    expect((await maintenance.watch(second).first).single.brews, 1);
  });

  test('backup restores history, checks references, reads v43 and protects method deletion', () async {
    final id = await maintenance.save(reminder);
    await maintenance.record(
      MaintenanceEvent(id: '', reminderId: id, timeMs: date(26), notes: 'Test'),
    );
    expect(
      await repo.methodDeletionBlockers(method),
      contains(EquipmentDeletionBlocker.maintenance),
    );
    final backup = JournalBackup(db);
    final json = await backup.exportJson();
    await maintenance.delete(id);
    expect(await maintenance.history(method).first, isEmpty);
    await backup.restoreJson(json);
    expect((await maintenance.history(method).first).single.notes, 'Test');
    expect((await read()).single.days, 5);
    final source = jsonDecode(json) as Map<String, dynamic>;
    final data = source['data'] as Map<String, dynamic>;
    data['maintenanceReminders'] = <Object>[];
    await expectLater(
      backup.restoreJson(jsonEncode(source)),
      throwsFormatException,
    );
    expect((await read()).single.days, 5);
    data.remove('maintenanceReminders');
    data.remove('maintenanceEvents');
    await expectLater(
      backup.restoreJson(jsonEncode(source)),
      throwsFormatException,
    );
    source['version'] = 43;
    await backup.restoreJson(jsonEncode(source));
    expect(await read(), isEmpty);
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/repositories/piston_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/data/services/piston_history_client.dart';
import 'package:holybeans/domain/meticulous/piston_analysis.dart';

import 'helpers/piston_fake.dart';
import 'helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late String method;
  setUp(() async {
    db = memoryDatabase();
    repo = JournalRepository(db);
    method = await repo.createMethod(
      name: 'Meticulous',
      machine: 'meticulous',
      machineAddress: 'meticulous.local',
    );
  });
  tearDown(() async => db.close());
  Future<void> sync(FakePistonSource s, {bool Function()? cancelled}) => repo
      .piston
      .sync(method, s, cancelled: cancelled ?? () => false, onProgress: (_) {});
  test('first download is paged; reopening reads only new details and survives another method/address', () async {
    final rows = pistonFixture();
    final first = FakePistonSource(rows);
    await sync(first);
    expect(first.starts.length, greaterThan(1));
    expect(first.fetched.length, 280);
    expect(first.closed, true);
    expect((await repo.piston.load(method)).complete, true);
    final next = FakePistonSource(pistonFixture(count: 282));
    await sync(next);
    expect(next.starts.first, rows.last.timeMs - 1000);
    expect(next.fetched, ['shot-280', 'shot-281']);
    final same = FakePistonSource(pistonFixture(count: 282));
    await sync(same);
    expect(same.fetched, isEmpty);
    final other = await repo.createMethod(name: 'Same machine');
    await repo.piston.sync(
      other,
      FakePistonSource(pistonFixture(count: 282)),
      cancelled: () => false,
      onProgress: (_) {},
    );
    expect((await repo.piston.load(other)).readings.length, 282);
    expect(await db.select(db.pistonMeasurements).get(), hasLength(282));
    expect(await repo.allBrews(), isEmpty);
    expect(await repo.allCoffees(), isEmpty);
  });
  test('failed block does not advance cursor and resume skips already saved details', () async {
    final first = FakePistonSource(pistonFixture(), failAfter: 140);
    await expectLater(sync(first), throwsStateError);
    final partial = await repo.piston.load(method);
    expect(partial.complete, false);
    expect(partial.readings.length, 148);
    final resumed = FakePistonSource(pistonFixture());
    await sync(resumed);
    expect(
      resumed.fetched.toSet().intersection(first.fetched.toSet()),
      isEmpty,
    );
    expect((await repo.piston.load(method)).readings.length, 280);
  });
  test(
    'identical timestamps and repeated current values preserve every UUID',
    () async {
      final rows = [
        for (final r in pistonFixture(count: 270))
          PistonReading(
            shotId: r.shotId,
            timeMs: 1000000,
            samples: 5,
            current: 1,
            speed: 9,
          ),
      ];
      final source = FakePistonSource(rows);
      await sync(source);
      expect((await repo.piston.load(method)).readings, hasLength(270));
      expect(source.fetched.toSet(), hasLength(270));
    },
  );
  test(
    'offline and cancellation keep cache; a different serial never mixes it',
    () async {
      await sync(FakePistonSource(pistonFixture(count: 3)));
      await expectLater(
        sync(FakePistonSource([], offline: true)),
        throwsStateError,
      );
      expect((await repo.piston.load(method)).readings, hasLength(3));
      await expectLater(
        sync(FakePistonSource(pistonFixture()), cancelled: () => true),
        throwsA(isA<PistonSyncCancelled>()),
      );
      await sync(FakePistonSource(pistonFixture(count: 2), machine: 'second'));
      expect((await repo.piston.load(method)).readings, hasLength(2));
      expect(await db.select(db.pistonMeasurements).get(), hasLength(5));
    },
  );
  test('skips isolated gaps across pages and retries only missing shots after reopening', () async {
    final rows = pistonFixture();
    final pending = {'shot-2', 'shot-127', 'shot-143'};
    final isolated = <String>[];
    final source = FakePistonSource(
      rows,
      onRead: (ids) {
        if (ids.any(pending.contains)) {
          if (ids.length == 1) isolated.add(ids.single);
          throw const PistonDataException(PistonDataIssue.emptyCurve);
        }
      },
    );
    final report = PistonSyncDiagnostics();
    final progress = <int>[];
    await repo.piston.sync(
      method,
      source,
      cancelled: () => false,
      diagnostics: report,
      onProgress: progress.add,
    );
    expect(isolated, unorderedEquals(pending));
    expect(report.pending, 3);
    expect(report.firstPendingMs, rows[2].timeMs);
    expect(report.firstProblem?.code, PistonDataIssue.emptyCurve.name);
    expect(progress.last, 277);
    final partial = await repo.piston.load(method);
    expect(partial.complete, isFalse);
    expect(partial.checkedAtMs, isNull);
    expect(partial.readings, hasLength(277));
    expect(partial.readings.last.shotId, rows.last.shotId);
    final next = FakePistonSource(pistonFixture(count: 281));
    repo = JournalRepository(db);
    await sync(next);
    expect(next.fetched, unorderedEquals([...pending, 'shot-280']));
    final full = await repo.piston.load(method);
    expect(full.complete, isTrue);
    expect(full.checkedAtMs, isNotNull);
    expect(full.readings, hasLength(281));
  });

  test(
    'an incremental gap invalidates completion but retains the last full check',
    () async {
      await sync(FakePistonSource(pistonFixture(count: 10)));
      final previous = await repo.piston.load(method);
      final rows = pistonFixture(count: 18);
      await sync(
        FakePistonSource(
          rows,
          onRead: (ids) {
            if (ids.contains('shot-10')) throw const FormatException();
          },
        ),
      );
      final partial = await repo.piston.load(method);
      expect(partial.complete, isFalse);
      expect(partial.checkedAtMs, previous.checkedAtMs);
      expect(partial.readings, hasLength(17));
      final next = FakePistonSource(rows);
      await sync(next);
      expect(next.fetched, ['shot-10']);
      expect((await repo.piston.load(method)).complete, isTrue);
    },
  );

  test('smaller responses recover the entire batch', () async {
    final source = FakePistonSource(
      pistonFixture(count: 10),
      onRead: (ids) {
        if (ids.length > 3) {
          throw const MeticulousException(
            'size',
            kind: MeticulousFailure.tooLarge,
          );
        }
      },
    );
    await sync(source);
    expect(source.fetched, hasLength(10));
    expect((await repo.piston.load(method)).complete, isTrue);
  });

  for (final (error, attempts) in [
    (PairingFailure.denied, 1),
    (const MeticulousException('offline'), 1),
    (
      const MeticulousException(
        'busy',
        kind: MeticulousFailure.http,
        status: 429,
      ),
      1,
    ),
    (const MeticulousException('timeout', kind: MeticulousFailure.timeout), 2),
  ]) {
    test('stops recovery on $error', () async {
      var calls = 0;
      final source = FakePistonSource(
        pistonFixture(),
        onRead: (ids) {
          calls++;
          throw error;
        },
      );
      await expectLater(sync(source), throwsA(same(error)));
      expect(calls, attempts);
      expect(source.closed, isTrue);
      expect((await repo.piston.load(method)).readings, isEmpty);
    });
  }

  test('cancellation between split requests keeps the saved half', () async {
    final rows = pistonFixture(count: 10);
    final source = FakePistonSource(
      rows,
      onRead: (ids) {
        if (ids.length > 5) throw const FormatException();
      },
    );
    var stop = false;
    await expectLater(
      repo.piston.sync(
        method,
        source,
        cancelled: () => stop,
        onProgress: (_) => stop = true,
      ),
      throwsA(isA<PistonSyncCancelled>()),
    );
    expect(source.fetched, hasLength(5));
    final next = FakePistonSource(rows);
    await sync(next);
    expect(next.fetched, rows.skip(5).map((shot) => shot.shotId));
  });

  test('backup round trip preserves cache, cursor and maintenance; older backups clear only new data', () async {
    await sync(FakePistonSource(pistonFixture(count: 4)));
    await repo.piston.saveService(
      'machine',
      PistonService(
        id: 'service',
        timeMs: DateTime(2026, 1, 2).millisecondsSinceEpoch,
        kind: 'grease',
        notes: 'Recorded',
      ),
    );
    final backup = JournalBackup(db);
    final source = await backup.exportJson();
    await backup.restoreJson(source);
    final restored = await repo.piston.load(method);
    expect(restored.readings, hasLength(4));
    expect(restored.services.single.notes, 'Recorded');
    expect(restored.complete, true);
    final next = FakePistonSource(pistonFixture(count: 5));
    await sync(next);
    expect(next.fetched, ['shot-4']);
    final decoded = jsonDecode(source) as Map<String, dynamic>;
    decoded['version'] = 34;
    (decoded['data'] as Map).removeWhere(
      (k, v) => k.toString().startsWith('piston'),
    );
    await backup.restoreJson(jsonEncode(decoded));
    expect((await repo.piston.load(method)).serial, isNull);
    expect(await repo.allMethods(), hasLength(1));
  });
  test('invalid backup is rejected before replacing data', () async {
    await sync(FakePistonSource(pistonFixture(count: 2)));
    final source = jsonDecode(await JournalBackup(db).exportJson());
    source['data']['pistonMeasurements'][0]['serial'] = 'missing';
    await expectLater(
      JournalBackup(db).restoreJson(jsonEncode(source)),
      throwsFormatException,
    );
    expect((await repo.piston.load(method)).readings, hasLength(2));
    source['data'].remove('pistonMaintenances');
    await expectLater(
      JournalBackup(db).restoreJson(jsonEncode(source)),
      throwsFormatException,
    );
  });
}

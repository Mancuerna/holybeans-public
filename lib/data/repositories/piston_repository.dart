import 'dart:math' as math;

import 'package:drift/drift.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/data/services/piston_history_client.dart';
import 'package:holybeans/domain/meticulous/piston_analysis.dart';
import 'package:uuid/uuid.dart';

class PistonSnapshot {
  const PistonSnapshot({
    this.serial,
    this.checkedAtMs,
    this.complete = false,
    this.readings = const [],
    this.services = const [],
  });
  final String? serial;
  final int? checkedAtMs;
  final bool complete;
  final List<PistonReading> readings;
  final List<PistonService> services;
}

class PistonSyncCancelled implements Exception {}

enum PistonStage { machine, shotIndex, readings, storage }

class PistonProblem {
  const PistonProblem._(this.kind, this.code, [this.status]);

  factory PistonProblem.from(Object error) => switch (error) {
    MeticulousException(:final kind, :final status) => PistonProblem._(
      kind,
      kind.name,
      status,
    ),
    PistonDataException(:final issue) => PistonProblem._(
      MeticulousFailure.invalidData,
      issue.name,
    ),
    FormatException() => PistonProblem._(
      MeticulousFailure.invalidData,
      MeticulousFailure.invalidData.name,
    ),
    _ => const PistonProblem._(null, 'unknown'),
  };

  final MeticulousFailure? kind;
  final String code;
  final int? status;

  String get description => status == null ? code : '$code $status';
}

/// Per-attempt diagnostics. Never retain addresses, serials, IDs or payloads.
class PistonSyncDiagnostics {
  PistonStage stage = PistonStage.machine;
  int pending = 0;
  int? firstPendingMs;
  PistonProblem? firstProblem;

  void reset() {
    stage = PistonStage.machine;
    pending = 0;
    firstPendingMs = null;
    firstProblem = null;
  }
}

class PistonRepository {
  PistonRepository(this.database);
  final AppDatabase database;
  final Set<String> _syncing = {};

  Future<PistonSnapshot> load(String methodId) =>
      database.transaction(() async {
        final link = await (database.select(
          database.pistonMethodLinks,
        )..where((r) => r.methodId.equals(methodId))).getSingleOrNull();
        if (link == null) return const PistonSnapshot();
        final machine = await (database.select(
          database.pistonMachines,
        )..where((r) => r.serial.equals(link.serial))).getSingle();
        final readings =
            await (database.select(database.pistonMeasurements)
                  ..where((r) => r.serial.equals(link.serial))
                  ..orderBy([(r) => OrderingTerm.asc(r.timeMs)]))
                .get();
        final services =
            await (database.select(database.pistonMaintenances)
                  ..where((r) => r.serial.equals(link.serial))
                  ..orderBy([(r) => OrderingTerm.asc(r.timeMs)]))
                .get();
        return PistonSnapshot(
          serial: link.serial,
          checkedAtMs: machine.checkedAtMs,
          complete: machine.complete,
          readings: List.unmodifiable(
            readings.map(
              (r) => PistonReading(
                shotId: r.shotId,
                timeMs: r.timeMs,
                samples: r.samples,
                current: r.current,
                speed: r.speed,
              ),
            ),
          ),
          services: List.unmodifiable(
            services.map(
              (r) => PistonService(
                id: r.id,
                timeMs: r.timeMs,
                kind: r.kind,
                notes: r.notes,
              ),
            ),
          ),
        );
      });

  Future<void> sync(
    String methodId,
    PistonHistorySource source, {
    required bool Function() cancelled,
    required void Function(int) onProgress,
    PistonSyncDiagnostics? diagnostics,
  }) async {
    void check() {
      if (cancelled()) throw PistonSyncCancelled();
    }

    final report = diagnostics ?? PistonSyncDiagnostics();
    String? locked;
    try {
      report.reset();
      final serial = await source.serial();
      check();
      if (!_syncing.add(serial)) throw StateError('Machine already updating');
      locked = serial;
      report.stage = PistonStage.storage;
      await database.transaction(() async {
        await database
            .into(database.pistonMachines)
            .insert(
              PistonMachinesCompanion.insert(serial: serial),
              mode: InsertMode.insertOrIgnore,
            );
        await database
            .into(database.pistonMethodLinks)
            .insertOnConflictUpdate(
              PistonMethodLinksCompanion.insert(
                methodId: methodId,
                serial: serial,
              ),
            );
      });
      final machine = await (database.select(
        database.pistonMachines,
      )..where((r) => r.serial.equals(serial))).getSingle();
      final existing = await (database.select(
        database.pistonMeasurements,
      )..where((r) => r.serial.equals(serial))).get();
      final known = {
        for (final r in existing)
          if (r.algorithm == pistonAlgorithmVersion) r.shotId,
      };
      var cursor = existing.any((r) => r.algorithm != pistonAlgorithmVersion)
          ? null
          : machine.cursorMs;
      var limit = 128;
      var processed = 0;
      var consecutiveTimeouts = 0;
      var consecutiveResponseFailures = 0;
      Future<void> download(List<PistonShotIndex> batch) async {
        check();
        report.stage = PistonStage.readings;
        final ids = batch.map((shot) => shot.id).toList();
        final List<PistonReading> rows;
        try {
          rows = await source.readings(ids);
          if (rows.length != ids.length ||
              rows.map((r) => r.shotId).toSet().length != ids.length ||
              !rows.every((r) => ids.contains(r.shotId))) {
            throw const PistonDataException(PistonDataIssue.incompleteBatch);
          }
        } on Exception catch (error) {
          check();
          if (error is! FormatException &&
              !(error is MeticulousException && error.canSplit)) {
            rethrow;
          }
          final problem = PistonProblem.from(error);
          // Stop probing a stalled machine or a consistently failing endpoint.
          if (problem.kind == MeticulousFailure.timeout &&
              ++consecutiveTimeouts >= 2) {
            rethrow;
          }
          if (batch.length > 1) {
            final mid = batch.length ~/ 2;
            await download(batch.sublist(0, mid));
            await download(batch.sublist(mid));
            return;
          }
          if ((error is MeticulousException ||
                  error is PistonDataException &&
                      error.issue == PistonDataIssue.missingHistory) &&
              ++consecutiveResponseFailures >= 3) {
            rethrow;
          }
          if (report.pending == 0) {
            report.stage = PistonStage.storage;
            await (database.update(database.pistonMachines)
                  ..where((r) => r.serial.equals(serial)))
                .write(const PistonMachinesCompanion(complete: Value(false)));
            report.firstPendingMs = batch.single.timeMs;
            report.firstProblem = problem;
          }
          report.pending++;
          // Overlapping pages must not retry a rejected shot in this run.
          known.add(batch.single.id);
          return;
        }
        check();
        consecutiveTimeouts = consecutiveResponseFailures = 0;
        report.stage = PistonStage.storage;
        await _saveReadings(serial, rows);
        known.addAll(ids);
        processed += rows.length;
        onProgress(processed);
      }

      while (true) {
        report.stage = PistonStage.shotIndex;
        check();
        final since = cursor == null ? null : math.max(0, cursor - 1000);
        final page = await source.index(sinceMs: since, limit: limit);
        check();
        if (page.length > limit ||
            page.any((p) => since != null && p.timeMs < since - 1)) {
          throw const PistonDataException(PistonDataIssue.invalidPage);
        }
        final shots = {for (final shot in page) shot.id: shot};
        final missing = shots.values
            .where((shot) => !known.contains(shot.id))
            .toList();
        for (var offset = 0; offset < missing.length; offset += 10) {
          await download(
            missing.sublist(offset, math.min(offset + 10, missing.length)),
          );
        }
        check();
        report.stage = PistonStage.storage;
        // Walk past gaps in memory, but keep the durable cursor before the
        // first gap. Next time only missing details will be fetched.
        final next = page.isEmpty ? cursor : page.last.timeMs;
        if (report.pending == 0) {
          await (database.update(
            database.pistonMachines,
          )..where((r) => r.serial.equals(serial))).write(
            PistonMachinesCompanion(
              cursorMs: Value(next),
              complete: Value(page.length < limit || machine.complete),
              checkedAtMs: page.length < limit
                  ? Value(DateTime.now().millisecondsSinceEpoch)
                  : const Value.absent(),
            ),
          );
        }
        if (page.length < limit) break;
        report.stage = PistonStage.shotIndex;
        if (next == cursor) {
          if (limit >= 8192) {
            throw const PistonDataException(PistonDataIssue.repeatedTimestamp);
          }
          limit *= 2;
        } else {
          limit = 128;
        }
        cursor = next;
      }
    } finally {
      if (locked != null) _syncing.remove(locked);
      source.close();
    }
  }

  Future<void> _saveReadings(String serial, List<PistonReading> rows) async {
    await database.transaction(() async {
      await database.batch((b) {
        for (final r in rows) {
          b.insert(
            database.pistonMeasurements,
            PistonMeasurementsCompanion.insert(
              serial: serial,
              shotId: r.shotId,
              timeMs: r.timeMs,
              samples: r.samples,
              current: Value(r.current),
              speed: Value(r.speed),
              algorithm: pistonAlgorithmVersion,
            ),
            mode: InsertMode.insertOrReplace,
          );
        }
      });
    });
  }

  Future<void> saveService(String serial, PistonService service) async {
    if (!PistonService.kinds.contains(service.kind) ||
        service.timeMs < 0 ||
        service.timeMs > DateTime.now().millisecondsSinceEpoch ||
        service.notes.length > 2000) {
      throw const FormatException('Invalid maintenance');
    }
    await database
        .into(database.pistonMaintenances)
        .insertOnConflictUpdate(
          PistonMaintenancesCompanion.insert(
            id: service.id.isEmpty ? const Uuid().v4() : service.id,
            serial: serial,
            timeMs: service.timeMs,
            kind: service.kind,
            notes: service.notes.trim(),
          ),
        );
  }

  Future<void> deleteService(String serial, String id) => (database.delete(
    database.pistonMaintenances,
  )..where((r) => r.serial.equals(serial) & r.id.equals(id))).go();
}

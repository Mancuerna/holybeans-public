import 'package:flutter/foundation.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/repositories/piston_repository.dart';
import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/data/services/piston_history_client.dart';
import 'package:holybeans/domain/meticulous/piston_analysis.dart';

class PistonModel extends ChangeNotifier {
  PistonModel(this.repository, this.methodId, this.address, {this.onPair});
  final PairMeticulous? onPair;
  PairingFailure? pairingFailure;
  final PistonRepository repository;
  final String methodId;
  final String address;
  PistonSnapshot data = const PistonSnapshot();
  bool loading = true;
  bool busy = false;
  PistonSyncDiagnostics diagnostics = PistonSyncDiagnostics();
  PistonProblem? problem;
  bool get failed => problem != null;

  String get diagnosticText => [
    'HolyBeans · Meticulous · piston',
    'processed=$processed pending=${diagnostics.pending}',
    if (problem case final failure?)
      'stage=${diagnostics.stage.name} error=${failure.description}',
    if (diagnostics.firstPendingMs case final time?)
      'firstPending=${DateTime.fromMillisecondsSinceEpoch(time, isUtc: true).toIso8601String()} error=${diagnostics.firstProblem?.description}',
  ].join('\n');

  bool loadFailed = false;
  int processed = 0;
  bool _disposed = false;
  bool _cancelled = false;
  PistonHistorySource? _source;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> open() async {
    try {
      data = await repository.load(methodId);
      loadFailed = false;
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.piston);
      loadFailed = true;
    }
    loading = false;
    _notify();
    if (!_disposed && !loadFailed && data.serial != null) await refresh();
  }

  Future<void> refresh() async {
    if (busy || _disposed) return;
    busy = true;
    problem = null;
    diagnostics = PistonSyncDiagnostics();
    pairingFailure = null;
    processed = 0;
    _cancelled = false;
    _notify();
    try {
      _source = connectPistonHistory(address, onPair: onPair);
      await repository.sync(
        methodId,
        _source!,
        diagnostics: diagnostics,
        cancelled: () => _cancelled || _disposed,
        onProgress: (count) {
          processed = count;
          _notify();
        },
      );
    } on PairingFailure catch (failure) {
      if (!_cancelled && !_disposed) pairingFailure = failure;
    } on Object catch (error, stack) {
      if (!_cancelled && !_disposed) {
        reportAreaError(error, stack, area: ReportArea.piston);
        problem = PistonProblem.from(error);
      }
    } finally {
      _source?.close();
      _source = null;
      if (!_disposed) {
        try {
          data = await repository.load(methodId);
          loadFailed = false;
        } on Object catch (error, stack) {
          reportAreaError(error, stack, area: ReportArea.piston);
          loadFailed = true;
        }
        busy = false;
        _notify();
      }
    }
  }

  void cancel() {
    _cancelled = true;
    _source?.close();
  }

  Future<bool> save(PistonService service) async {
    try {
      await repository.saveService(data.serial!, service);
      data = await repository.load(methodId);
      _notify();
      return true;
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.piston);
      return false;
    }
  }

  Future<bool> delete(PistonService service) async {
    try {
      await repository.deleteService(data.serial!, service.id);
      data = await repository.load(methodId);
      _notify();
      return true;
    } on Object catch (error, stack) {
      reportAreaError(error, stack, area: ReportArea.piston);
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}

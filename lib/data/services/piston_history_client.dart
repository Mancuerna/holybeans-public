import 'dart:io';
import 'dart:isolate';

import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/domain/meticulous/piston_analysis.dart';

typedef PistonShotIndex = ({String id, int timeMs});

enum PistonDataIssue {
  missingHistory,
  invalidRow,
  invalidIdentity,
  emptyCurve,
  incompleteBatch,
  invalidPage,
  repeatedTimestamp,
}

class PistonDataException extends FormatException {
  const PistonDataException(this.issue);
  final PistonDataIssue issue;

  @override
  String toString() => 'Invalid piston history (${issue.name})';
}

abstract interface class PistonHistorySource {
  Future<String> serial();
  Future<List<PistonShotIndex>> index({int? sinceMs, int limit = 128});
  Future<List<PistonReading>> readings(List<String> ids);
  void close();
}

PistonHistorySource Function(String address, {PairMeticulous? onPair})
connectPistonHistory = PistonHistoryClient.new;

class PistonHistoryClient implements PistonHistorySource {
  PistonHistoryClient(
    String address, {
    HttpClient? client,
    PairMeticulous? onPair,
    Duration timeout = const Duration(seconds: 30),
  }) : _http = MeticulousHttp(
         address,
         client: client,
         onPair: onPair,
         timeout: timeout,
       );

  final MeticulousHttp _http;
  Uri get base => _http.base;
  @override
  Future<String> serial() => _http.serial();

  Future<List<Map<String, dynamic>>> _history(
    Map<String, dynamic> query,
  ) async {
    final body = await _http.get(
      '/api/v1/history',
      query,
      allowBatchRetry: query.containsKey('ids'),
    );
    if (body is! Map || body['history'] is! List) {
      throw const PistonDataException(PistonDataIssue.missingHistory);
    }
    return (body['history'] as List).map((r) {
      if (r is! Map<String, dynamic>) {
        throw const PistonDataException(PistonDataIssue.invalidRow);
      }
      final time = pistonNumber(r['time']);
      // Both the partial-history header and diagnostics display a DateTime.
      const maxSeconds = 100000000 * Duration.secondsPerDay;
      if (r['id'] is! String ||
          (r['id'] as String).isEmpty ||
          time == null ||
          time < 0 ||
          time > maxSeconds) {
        throw const PistonDataException(PistonDataIssue.invalidIdentity);
      }
      return r;
    }).toList();
  }

  @override
  Future<List<PistonShotIndex>> index({int? sinceMs, int limit = 128}) async {
    final rows = await _history({
      'dump_data': 'false',
      'sort': 'asc',
      'max_results': '$limit',
      if (sinceMs != null) 'start_date': '${sinceMs / 1000}',
    });
    return rows.map((r) {
      return (
        id: r['id'] as String,
        timeMs: (pistonNumber(r['time'])! * 1000).round(),
      );
    }).toList()..sort((a, b) => a.timeMs.compareTo(b.timeMs));
  }

  @override
  Future<List<PistonReading>> readings(List<String> ids) async {
    if (ids.isEmpty || ids.length > 10) {
      throw ArgumentError('History batch must contain 1–10 shots');
    }
    final rows = await _history({
      'ids': ids,
      'max_results': '${ids.length}',
      'dump_data': 'true',
    });
    if (rows.any((r) => r['data'] is! List || (r['data'] as List).isEmpty)) {
      throw const PistonDataException(PistonDataIssue.emptyCurve);
    }
    final result = await _analyzeHistory(rows);
    if (result.map((r) => r.shotId).toSet().length != ids.length ||
        !result.every((r) => ids.contains(r.shotId))) {
      throw const PistonDataException(PistonDataIssue.incompleteBatch);
    }
    return result;
  }

  @override
  void close() => _http.close();
}

Future<List<PistonReading>> _analyzeHistory(List<Map<String, dynamic>> rows) =>
    Isolate.run(() => rows.map(analyzePiston).toList());

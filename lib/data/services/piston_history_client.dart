import 'dart:io';
import 'dart:isolate';

import 'package:holybeans/data/services/meticulous_http.dart';
import 'package:holybeans/domain/meticulous/piston_analysis.dart';

typedef PistonShotIndex = ({String id, int timeMs});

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
  }) : _http = MeticulousHttp(
         address,
         client: client,
         onPair: onPair,
         timeout: const Duration(seconds: 30),
       );

  final MeticulousHttp _http;
  Uri get base => _http.base;
  @override
  Future<String> serial() => _http.serial();

  Future<List<Map<String, dynamic>>> _history(
    Map<String, dynamic> query,
  ) async {
    final body = await _http.get('/api/v1/history', query);
    if (body is! Map || body['history'] is! List) {
      throw const FormatException('Missing history');
    }
    return (body['history'] as List).map((r) {
      if (r is! Map<String, dynamic>) {
        throw const FormatException('Invalid history row');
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
      final id = r['id'];
      final time = pistonNumber(r['time']);
      if (id is! String || id.isEmpty || time == null || time < 0) {
        throw const FormatException('Invalid history identity');
      }
      return (id: id, timeMs: (time * 1000).round());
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
      throw const FormatException('Shot not fully available yet');
    }
    final result = await _analyzeHistory(rows);
    if (result.map((r) => r.shotId).toSet().length != ids.length ||
        !result.every((r) => ids.contains(r.shotId))) {
      throw const FormatException('Incomplete history batch');
    }
    return result;
  }

  @override
  void close() => _http.close();
}

Future<List<PistonReading>> _analyzeHistory(List<Map<String, dynamic>> rows) =>
    Isolate.run(() => rows.map(analyzePiston).toList());

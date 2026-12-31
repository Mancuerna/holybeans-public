import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/repositories/piston_repository.dart';
import 'package:holybeans/data/services/piston_history_client.dart';

import 'helpers/test_database.dart';
import 'piston_analysis_test.dart' show sample;

void main() {
  test(
    'only GET machine/history, with incremental index and repeated IDs',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final requests = <Uri>[];
      server.listen((r) async {
        expect(r.method, 'GET');
        requests.add(r.uri);
        final Object body;
        if (r.uri.path == '/api/v1/machine') {
          body = {'serial': 'test-serial'};
        } else if (r.uri.queryParameters['dump_data'] == 'false') {
          body = {
            'history': [
              {'id': 'one', 'time': 1000},
              {'id': 'two', 'time': 1001},
            ],
          };
        } else {
          expect(r.uri.queryParametersAll['ids'], ['one', 'two']);
          body = {
            'history': [
              for (final id in ['one', 'two'])
                {
                  'id': id,
                  'time': 1000,
                  'data': [
                    sample(status: 'Extraction'),
                    for (var i = 0; i < 5; i++) sample(),
                  ],
                },
            ],
          };
        }
        r.response.write(jsonEncode(body));
        await r.response.close();
      });
      final client = PistonHistoryClient('http://127.0.0.1:${server.port}');
      try {
        expect(await client.serial(), 'test-serial');
        expect(await client.index(sinceMs: 999000), hasLength(2));
        expect(
          (await client.readings(['one', 'two'])).every((r) => r.usable),
          true,
        );
        expect(requests[1].queryParameters['start_date'], '999.0');
      } finally {
        client.close();
        await server.close(force: true);
      }
    },
  );
  for (final failure in [
    'empty',
    'missing',
    'json',
    'http',
    'timeout',
    'date',
  ]) {
    test('a $failure response allows subsequent history reads', () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final db = memoryDatabase();
      addTearDown(db.close);
      final repository = PistonRepository(db);
      final method = await JournalRepository(db)
          .createMethod(name: 'Meticulous');
      final batches = <List<String>>[];
      server.listen((request) async {
        final response = request.response;
        final ids = request.uri.queryParametersAll['ids'];
        if (request.uri.path == '/api/v1/machine') {
          response.write('{"serial":"s"}');
        } else if (ids == null) {
          response.write(
            '{"history":[{"id":"a","time":1},{"id":"b","time":2}]}',
          );
        } else {
          batches.add(ids);
          if (failure == 'timeout' && ids.length > 1) return;
          if (ids.contains('a') && failure == 'http') {
            response.statusCode = 500;
          } else if (ids.contains('a') && failure == 'json') {
            response.write('invalid');
          } else {
            response.write(
              jsonEncode({
                'history': [
                  for (final id in ids)
                    if (id != 'a' || failure != 'missing')
                      {
                        'id': id,
                        'time': id == 'a' ? (failure == 'date' ? 1e30 : 1) : 2,
                        'data': id == 'a' && failure == 'empty'
                            ? <Object?>[]
                            : [sample()],
                      },
                ],
              }),
            );
          }
        }
        await response.close();
      });
      final report = PistonSyncDiagnostics();
      final source = PistonHistoryClient(
        '127.0.0.1:${server.port}',
        timeout: const Duration(seconds: 1),
      );
      await repository.sync(
        method,
        source,
        cancelled: () => false,
        onProgress: (_) {},
        diagnostics: report,
      );
      expect(batches, [
        ['a', 'b'],
        ['a'],
        ['b'],
      ]);
      final snapshot = await repository.load(method);
      expect(snapshot.readings.last.shotId, 'b');
      expect(snapshot.complete, failure == 'timeout');
      expect(report.pending, failure == 'timeout' ? 0 : 1);
      if (failure == 'http') expect(report.firstProblem?.status, 500);
    });
  }

  for (final redirect in [true, false]) {
    test(
      redirect
          ? 'rejects redirects without following them'
          : 'rejects missing requested shots',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        var count = 0;
        server.listen((r) async {
          count++;
          if (redirect) {
            r.response.statusCode = 302;
            r.response.headers.set('location', '/other');
          } else {
            r.response.write('{"history":[]}');
          }
          await r.response.close();
        });
        final client = PistonHistoryClient('http://127.0.0.1:${server.port}');
        try {
          await expectLater(
            client.readings(['missing']),
            throwsA(isA<Exception>()),
          );
          expect(count, 1);
        } finally {
          client.close();
          await server.close(force: true);
        }
      },
    );
  }
}

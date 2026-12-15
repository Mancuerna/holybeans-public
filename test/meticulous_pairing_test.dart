import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/meticulous_client.dart';
import 'package:holybeans/data/services/piston_history_client.dart';

Future<bool> _approve(Uri machine, Future<void> Function() request) async {
  await request();
  return true;
}

void main() {
  late HttpServer server;
  late String address;
  late List<String> requests;
  late List<String?> credentials;
  late String serial;
  late String token;
  late bool rejectToken;
  late int promptStatus;
  late List<String> answers;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    address = '127.0.0.1:${server.port}';
    requests = [];
    credentials = [];
    serial = 'machine-one';
    token = 'token.one';
    rejectToken = false;
    promptStatus = 202;
    answers = ['approved'];
    server.listen((request) async {
      final path = request.uri.path;
      requests.add('${request.method} ${request.uri}');
      final header = request.headers.value(HttpHeaders.authorizationHeader);
      final response = request.response;
      response.headers.contentType = ContentType.json;
      if (path.startsWith('/api/v1/history')) {
        credentials.add(header);
        if (rejectToken || header != 'Bearer $token') {
          response.statusCode = 401;
        } else if (path.endsWith('/last')) {
          response.statusCode = 404;
        } else {
          response.write('{"history":[],"rating":"like"}');
        }
      } else {
        expect(header, isNull);
        switch (path) {
          case '/api/v1/machine':
            response.write(jsonEncode({'serial': serial}));
          case '/api/v1/auth/request':
            expect(request.method, 'POST');
            expect(jsonDecode(await utf8.decoder.bind(request).join()), {
              'name': 'HolyBeans',
            });
            response.statusCode = promptStatus;
            if (promptStatus == 307) {
              response.headers.set('location', '/redirected');
            }
            response.write('{"id":"req-1","expires_in":60}');
          case '/api/v1/auth/request/req-1':
            expect(request.method, 'GET');
            final status = answers.removeAt(0);
            response.write(
              jsonEncode({
                'status': status,
                if (status == 'approved') 'code': 'ONE-TIME',
              }),
            );
          case '/api/v1/auth/token':
            expect(request.method, 'POST');
            expect(jsonDecode(await utf8.decoder.bind(request).join()), {
              'name': 'HolyBeans',
              'code': 'ONE-TIME',
            });
            response.write(jsonEncode({'token': token}));
          default:
            fail('Unexpected route $path');
        }
      }
      await response.close();
    });
  });

  test('approval replays the original request and shares credentials with piston sync', () async {
    answers = ['pending', 'approved'];
    final client = MeticulousClient(address, onPair: _approve);
    addTearDown(client.close);
    expect(await client.recentShots(limit: 3, withCurves: true), isEmpty);
    expect(await client.rating('one'), 'like');
    expect(await client.lastFreePour(), isNull);
    const history = 'GET /api/v1/history?max_results=3&dump_data=true';
    expect(requests, [
      history,
      'GET /api/v1/machine',
      'POST /api/v1/auth/request',
      'GET /api/v1/auth/request/req-1',
      'GET /api/v1/auth/request/req-1',
      'POST /api/v1/auth/token',
      history,
      'GET /api/v1/history/rating/one',
      'GET /api/v1/history/pour-over/last',
    ]);
    requests.clear();
    final piston = PistonHistoryClient('http://$address');
    addTearDown(piston.close);
    expect(await piston.serial(), serial);
    expect(await piston.index(), isEmpty);
    expect(requests, hasLength(3));
    expect(credentials, [
      null,
      'Bearer token.one',
      'Bearer token.one',
      'Bearer token.one',
      null,
      'Bearer token.one',
    ]);
  });

  test('a revoked token is replaced once, including when pairing starts from piston sync', () async {
    final piston = PistonHistoryClient(address, onPair: _approve);
    addTearDown(piston.close);
    expect(await piston.index(), isEmpty);
    token = 'token.two';
    answers = ['approved'];
    final client = MeticulousClient(address, onPair: _approve);
    addTearDown(client.close);
    expect(await client.recentShots(), isEmpty);
    expect(credentials, [
      null,
      'Bearer token.one',
      null,
      'Bearer token.one',
      'Bearer token.two',
    ]);
    expect((await const FlutterSecureStorage().readAll()).values, [
      'token.two',
    ]);
  });

  test(
    'an address reused by another machine cannot receive the saved token',
    () async {
      final client = MeticulousClient(address, onPair: _approve);
      addTearDown(client.close);
      await client.recentShots();
      serial = 'machine-two';
      requests.clear();
      credentials.clear();
      final other = MeticulousClient(
        address,
        onPair: (_, request) async => false,
      );
      await expectLater(other.recentShots(), throwsA(PairingFailure.required));
      expect(credentials, [null]);
      expect(requests.where((r) => r.startsWith('POST')), isEmpty);
    },
  );

  test(
    'a second 401 stops without looping or retaining the rejected token',
    () async {
      rejectToken = true;
      final client = MeticulousClient(address, onPair: _approve);
      await expectLater(client.recentShots(), throwsA(PairingFailure.failed));
      expect(credentials, [null, 'Bearer token.one']);
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
    },
  );

  for (final (status, answer, error) in [
    (202, 'denied', PairingFailure.denied),
    (202, 'expired', PairingFailure.expired),
    (202, 'unexpected', PairingFailure.failed),
    (409, '', PairingFailure.busy),
    (429, '', PairingFailure.busy),
    (307, '', PairingFailure.failed),
  ]) {
    test('pairing stops safely on $status $answer', () async {
      promptStatus = status;
      answers = [answer];
      final client = MeticulousClient(address, onPair: _approve);
      await expectLater(client.lastFreePour(), throwsA(error));
      expect(requests, isNot(contains('POST /api/v1/auth/token')));
      expect(await const FlutterSecureStorage().readAll(), isEmpty);
      expect(credentials, [null]);
    });
  }
}

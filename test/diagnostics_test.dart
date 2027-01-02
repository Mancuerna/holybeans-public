import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/core/diagnostics.dart';
import 'package:holybeans/core/drive_http_exception.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/ui/settings/diagnostics_page.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'helpers/ui_test_support.dart';

const _build = '0123456789abcdef0123456789abcdef';
const _id = 'abcdef0123456789abcdef0123456789';
StackTrace _trace([int pc = 0x445240]) => StackTrace.fromString("""
build_id: '$_build'
isolate_dso_base: 7fe40aa00
    #00 abs 7ffabb22 virt ${pc.toRadixString(16).padLeft(16, '0')} _kDartSnapshotText+0x1
    #01 abs 7ffabb33 virt 445200 _kDartSnapshotText+0x2
    #02 abs 7ffabb44 unit 3 virt 445210 other
https://example.com/private
""");

void main() {
  late Diagnostics reports;
  late List<http.Request> requests;
  late List<bool> choices;
  setUp(() {
    requests = [];
    choices = [];
    reports = Diagnostics(
      sdk: 35,
      saveChoice: (value) async => choices.add(value),
      createClient: () => MockClient((request) async {
        requests.add(request);
        return http.Response(_id, 202);
      }),
    );
  });
  test(
    'release frames are bounded and never include user or device strings',
    () async {
      reports.record(
        Exception('ignored'),
        StackTrace.current,
        ReportArea.handled,
      );
      expect(reports.recent, isEmpty);
      for (var i = 0; i < 12; i++) {
        reports.record(
          const FileSystemException('token', '/private'),
          _trace(),
          ReportArea.startup,
        );
      }
      expect(reports.recent, hasLength(10));
      expect(requests, isEmpty);
      final report = reports.recent.first;
      expect(await reports.sendManual(report), _id);
      final request = requests.single;
      expect(request.url.toString(), 'https://errors.jacortes.me/v1/report');
      expect(request.followRedirects, isFalse);
      expect(request.headers['Content-Type'], 'application/json');
      expect(jsonDecode(request.body), {
        'build': _build,
        'frames': [0x445240, 0x445200],
        'area': 'startup',
        'kind': 'storage',
        'sdk': 35,
        'mode': 'manual',
      });
      expect(reports.automatic, isFalse);
      reports.clear();
      expect(reports.recent, isEmpty);
    },
  );
  group('Drive HTTP errors', () {
    void record(int status, {ReportArea area = ReportArea.drive}) {
      reports.record(DriveHttpException(status), _trace(), area);
    }

    test('manual reports include only the status in the category', () async {
      record(403);
      final report = reports.recent.single;
      final preview = report.payload(automatic: false);
      expect(jsonDecode(preview), {
        'build': _build,
        'frames': [0x445240, 0x445200],
        'area': 'drive',
        'kind': 'http.403',
        'sdk': 35,
        'mode': 'manual',
      });
      expect(await reports.sendManual(report), _id);
      expect(requests.single.body, preview);
    });

    test('only non-success HTTP statuses in Drive get a category', () {
      for (final status in [100, 199, 300, 401, 599]) {
        record(status);
        expect(reports.recent.first.kind, 'http.$status');
      }
      for (final status in [-1, 0, 99, 200, 299, 600, 123456]) {
        record(status);
        expect(reports.recent.first.kind, 'unexpected');
      }
      record(403, area: ReportArea.handled);
      expect(reports.recent.first.kind, 'unexpected');
    });

    test(
      'automatic reports deduplicate per status at the same frame',
      () async {
        await reports.setAutomatic(true);
        for (final status in [429, 429, 503]) {
          record(status);
          await Future<void>.delayed(Duration.zero);
        }
        expect(requests.map((r) => jsonDecode(r.body)['kind']), [
          'http.429',
          'http.503',
        ]);
      },
    );
  });
  group('Drive platform errors', () {
    void record(String code, {ReportArea area = ReportArea.drive}) {
      reports.record(
        PlatformException(
          code: code,
          message: 'private message',
          details: {'token': 'private token'},
          stacktrace: 'private stack',
        ),
        _trace(),
        area,
      );
    }

    test(
      'only fixed Drive categories reach the preview and manual upload',
      () async {
        for (final code in ['network', 'not_connected', 'busy', 'cancelled']) {
          record(code);
          final report = reports.recent.first;
          final preview = report.payload(automatic: false);
          expect(requests, isEmpty);
          expect(jsonDecode(preview), {
            'build': _build,
            'frames': [0x445240, 0x445200],
            'area': 'drive',
            'kind': 'platform.$code',
            'sdk': 35,
            'mode': 'manual',
          });
          expect(await reports.sendManual(report), _id);
          expect(requests.single.body, preview);
          requests.clear();
        }
      },
    );

    test('unknown codes and other features stay generic', () {
      for (final code in ['network/private', 'BUSY', 'busy\n', 'private', '']) {
        record(code);
      }
      record('network', area: ReportArea.piston);
      for (final report in reports.recent) {
        expect(report.kind, 'platform');
        expect(report.payload(automatic: true), isNot(contains('private')));
      }
    });

    test(
      'automatic reports distinguish codes at the same stack frame',
      () async {
        await reports.setAutomatic(true);
        for (final code in ['network', 'network', 'busy', 'private', 'other']) {
          record(code);
          await Future<void>.delayed(Duration.zero);
        }
        expect(requests.map((r) => jsonDecode(r.body)['kind']), [
          'platform.network',
          'platform.busy',
          'platform',
        ]);
        for (final request in requests) {
          expect(request.body, contains('"mode":"automatic"'));
          expect(request.body, isNot(contains('private')));
        }
      },
    );
  });
  test('opt-in covers new events only and deduplicates until exit', () async {
    void record(int pc) =>
        reports.record(StateError('private'), _trace(pc), ReportArea.drive);
    record(42);
    await reports.setAutomatic(true);
    expect(requests, isEmpty);
    for (final i in [1, 1, 2, 3, 4, 5, 6]) {
      record(i);
      await Future<void>.delayed(Duration.zero);
    }
    expect(requests, hasLength(5));
    expect(requests.first.body, contains('"mode":"automatic"'));
  });
  test(
    'disabling takes effect immediately and survives transport failure',
    () async {
      var attempts = 0;
      final offline = Diagnostics(
        sdk: 35,
        enabled: true,
        saveChoice: (_) async => throw StateError('storage'),
        createClient: () => MockClient((request) async {
          attempts++;
          throw const SocketException('offline');
        }),
      );
      offline.record(StateError('test'), _trace(), ReportArea.handled);
      await Future<void>.delayed(Duration.zero);
      expect(await offline.setAutomatic(false), isFalse);
      expect(await offline.setAutomatic(true), isFalse);
      offline.record(StateError('test'), _trace(123), ReportArea.handled);
      expect(offline.automatic, isFalse);
      expect(attempts, 1);
      expect(await offline.sendManual(offline.recent.first), isNull);
      expect(attempts, 2);
    },
  );
  testWidgets('manual preview, cancel, send once and clear local history', (
    tester,
  ) async {
    Diagnostics.current = reports;
    addTearDown(() => Diagnostics.current = null);
    reportAreaError(StateError('private'), _trace(), area: ReportArea.piston);
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('en'),
        home: DiagnosticsPage(reports: reports),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await tap('Review report');
    expect(
      find.text(reports.recent.single.payload(automatic: false)),
      findsOneWidget,
    );
    await tap('Cancel');
    expect(requests, isEmpty);
    await tap('Review report');
    await tap('Send this report');
    expect(find.text(_id), findsOneWidget);
    expect(requests, hasLength(1));
    await tap('OK');
    await tap('Clear the list on this device');
    expect(reports.recent, isEmpty);
    expect(choices, isEmpty);
  });
  testWidgets(
    'automatic reporting requires explicit consent and can be revoked',
    (tester) async {
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          home: DiagnosticsPage(reports: reports),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      await tap(find.byType(Switch));
      await tap(find.text('Cancelar'));
      expect(choices, isEmpty);
      await tap(find.byType(Switch));
      await tap(find.text('Aceptar y activar'));
      expect(reports.automatic, isTrue);
      await tap(find.byType(Switch));
      expect(choices, [true, false]);
      expect(reports.automatic, isFalse);
      reports.record(StateError('test'), _trace(), ReportArea.handled);
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
    },
  );
}

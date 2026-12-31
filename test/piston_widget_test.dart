import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/piston_history_client.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/equipment/piston/piston_chart.dart';
import 'package:holybeans/ui/equipment/piston/piston_page.dart';

import 'helpers/piston_fake.dart';
import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  for (final language in ['es', 'en']) {
    testWidgets('partial status, safe diagnostics and retry in $language', (
      tester,
    ) async {
      final db = memoryDatabase();
      final repo = JournalRepository(db);
      final method = await repo.createMethod(name: 'Meticulous');
      final original = connectPistonHistory;
      final rows = pistonFixture(count: 4);
      final source = FakePistonSource(
        rows,
        machine: 'private-serial',
        onRead: (ids) {
          if (ids.contains('shot-0')) {
            throw const PistonDataException(PistonDataIssue.emptyCurve);
          }
        },
      );
      connectPistonHistory = (_, {onPair}) => source;
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      });
      addTearDown(() async {
        messenger.setMockMethodCallHandler(SystemChannels.platform, null);
        connectPistonHistory = original;
        await db.close();
      });
      final s = lookupAppLocalizations(Locale(language));
      await tester.pumpWidget(
        localizedApp(
          locale: Locale(language),
          home: PistonPage(
            repository: repo.piston,
            methodId: method,
            address: 'private.local',
            name: 'Meticulous',
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> refresh() async {
        await tester.tap(find.byKey(const ValueKey('piston-refresh')));
        await tester.pumpAndSettle();
      }

      await refresh();
      final partial = find.textContaining(
        s.pistonPartial(
          3,
          formatRegionalDateTime(
            DateTime.fromMillisecondsSinceEpoch(rows.last.timeMs),
            regionalLocale,
          ),
        ),
      );
      expect(partial, findsOneWidget);
      expect(find.text(s.pistonNeverUpdated), findsNothing);
      expect(find.textContaining(s.pistonPending(1)), findsOneWidget);
      expect(find.textContaining(s.pistonInvalidData), findsOneWidget);
      expect(find.text(s.pistonOffline), findsNothing);
      await tester.tap(find.text(s.pistonCopyDiagnostics));
      await tester.pumpAndSettle();
      expect(copied, contains('processed=3 pending=1'));
      expect(copied, contains('error=emptyCurve'));
      expect(copied, isNot(contains('private')));
      expect(copied, isNot(contains('shot-0')));
      connectPistonHistory = (_, {onPair}) => FakePistonSource(
        rows,
        machine: 'private-serial',
        indexError: const PistonDataException(PistonDataIssue.invalidPage),
      );
      await refresh();
      expect(partial, findsOneWidget);
      expect(find.textContaining(s.pistonIndexError), findsOneWidget);
      expect(find.text(s.pistonOffline), findsNothing);
      expect(find.textContaining(s.pistonPending(1)), findsNothing);
      connectPistonHistory = (_, {onPair}) =>
          FakePistonSource(rows, machine: 'private-serial');
      await refresh();
      expect(partial, findsNothing);
      expect(find.textContaining(s.pistonUpdated), findsOneWidget);
      expect(find.text(s.pistonCopyDiagnostics), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'cached chart, range, maintenance and offline reopening in $language',
      (tester) async {
        tester.platformDispatcher.localeTestValue = const Locale('en', 'GB');
        addTearDown(tester.platformDispatcher.clearLocaleTestValue);
        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final db = memoryDatabase();
        final repo = JournalRepository(db);
        final method = await repo.createMethod(name: 'Meticulous');
        final original = connectPistonHistory;
        final source = FakePistonSource(pistonFixture());
        connectPistonHistory = (_, {onPair}) => source;
        addTearDown(() async {
          connectPistonHistory = original;
          await db.close();
        });
        final s = lookupAppLocalizations(Locale(language));
        await tester.pumpWidget(
          localizedApp(
            locale: Locale(language),
            home: PistonPage(
              repository: repo.piston,
              methodId: method,
              address: 'test',
              name: 'Meticulous',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(s.pistonStart), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('piston-refresh')));
        await tester.pumpAndSettle();
        expect(find.byType(PistonChart), findsOneWidget);
        await tester.tap(find.text(s.pistonAll));
        await tester.pumpAndSettle();
        expect(find.textContaining('07/10/2026'), findsWidgets);
        expect(find.textContaining('1.348 A'), findsOneWidget);
        expect(
          tester.widget<PistonChart>(find.byType(PistonChart)).points,
          hasLength(280),
        );
        await tester.tap(find.text(s.pistonSpeed));
        await tester.pumpAndSettle();
        expect(
          tester.widget<PistonChart>(find.byType(PistonChart)).speed,
          true,
        );
        expect(find.textContaining('9.87 mm/s'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('piston-add-service')),
          300,
        );
        await tester.tap(find.byKey(const ValueKey('piston-add-service')));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('piston-service-notes')),
          'Test maintenance',
        );
        await tester.tap(find.byKey(const ValueKey('piston-service-save')));
        await tester.pumpAndSettle();
        expect(
          (await repo.piston.load(method)).services.single.notes,
          'Test maintenance',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        connectPistonHistory = (_, {onPair}) =>
            FakePistonSource([], offline: true);
        await tester.pumpWidget(
          localizedApp(
            locale: Locale(language),
            home: PistonPage(
              repository: repo.piston,
              methodId: method,
              address: 'test',
              name: 'Meticulous',
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(s.pistonOffline), findsOneWidget);
        expect((await repo.piston.load(method)).readings, hasLength(280));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}

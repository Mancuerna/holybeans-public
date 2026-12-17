@Tags(['slow'])
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/scale_settings.dart';
import 'package:holybeans/data/services/ble_scale.dart';
import 'package:holybeans/data/services/scale.dart';
import 'package:holybeans/domain/scale_recording.dart';
import 'package:holybeans/ui/brews/brew_scale_session.dart';
import 'package:universal_ble/universal_ble.dart';

import 'helpers/fake_acaia_ble_platform.dart';
import 'helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  group('Acaia SDK', () {
    late FakeAcaiaBlePlatform platform;
    late AppDatabase db;
    late BleScale scale;
    final trace = <(String, Map<String, Object?>)>[];
    setUp(() {
      platform = FakeAcaiaBlePlatform();
      UniversalBle.setInstance(platform);
      db = memoryDatabase();
      trace.clear();
      scale = BleScale(
        ScaleSettings(db),
        trace: (event, data) => trace.add((event, data)),
      );
    });
    tearDown(() async {
      await scale.disconnect();
      scale.dispose();
      await db.close();
    });
    test(
      'filter after discarding a running brew recovers the same Pearl',
      () async {
        await scale.pair(FoundDevice(id: platform.id, name: platform.name));
        var now = DateTime(2026);
        final practice = BrewScaleSession(scale);
        practice.timerStarted(0);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(practice.recording, isTrue);
        practice.dispose();

        final brew = BrewScaleSession(scale, clock: () => now);
        addTearDown(brew.dispose);
        brew.requestStop = (_) => brew.timerStopped();
        brew.timerStarted(0);
        await Future<void>.delayed(const Duration(milliseconds: 150));
        now = now.add(const Duration(seconds: 3));
        platform.emit(10);
        await Future<void>.delayed(Duration.zero);
        expect(brew.pouredGrams, 10);
        expect(platform.connections, [platform.id]);
        final tares = platform.tareCount;
        platform.loseConnection();
        await Future<void>.delayed(Duration.zero);
        expect(scale.recoveringConnection, isTrue);
        expect(brew.recording, isTrue);
        platform.grams = 24;
        final recovered = Completer<void>();
        void observe() {
          if (scale.connected && !recovered.isCompleted) recovered.complete();
        }

        scale.addListener(observe);
        try {
          await recovered.future.timeout(const Duration(seconds: 4));
        } finally {
          scale.removeListener(observe);
        }
        await Future<void>.delayed(const Duration(milliseconds: 120));
        platform.emit(35);
        await Future<void>.delayed(Duration.zero);
        expect(brew.recording, isTrue);
        expect(brew.pouredGrams, 35);
        expect(brew.curve!.weight, containsAllInOrder([10, 24, 35]));
        expect(platform.connections, [platform.id, platform.id]);
        expect(platform.tareCount, tares);
        platform.button(10);
        await Future<void>.delayed(Duration.zero);
        expect(brew.recording, isFalse);
      },
    );
    test('filter stops when the Pearl cannot be recovered', () async {
      await scale.pair(FoundDevice(id: platform.id, name: platform.name));
      final brew = BrewScaleSession(scale);
      addTearDown(brew.dispose);
      final stopped = Completer<void>();
      brew.requestStop = (_) {
        brew.timerStopped();
        stopped.complete();
      };
      brew.timerStarted(0);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      platform.respond = false;
      platform.loseConnection();
      await Future<void>.delayed(Duration.zero);
      expect(brew.recording, isTrue);
      await stopped.future.timeout(const Duration(seconds: 10));
      expect(scale.status, DeviceStatus.failed);
      expect(brew.recording, isFalse);
    });

    test('battery and timer alone do not pair a scale', () async {
      platform.sendWeights = false;
      final pairing = scale.pair(
        FoundDevice(id: platform.id, name: platform.name),
      );
      await platform.opening.future;
      platform.event('timer', {'ms': 500, 'state': 'RUNNING'});
      await Future<void>.delayed(Duration.zero);
      expect(scale.connected, isFalse);
      expect(scale.reading, isNull);
      platform.loseConnection();
      await pairing;
      expect(scale.status, DeviceStatus.failed);
      expect(await scale.settings.load(), isNull);
      expect(platform.events, ['sdk.disconnect']);
    });

    test(
      'disconnect cancels discovery and ignores stale SDK callbacks',
      () async {
        platform.sendWeights = false;
        final device = FoundDevice(id: platform.id, name: platform.name);
        final pairing = scale.pair(device);
        await platform.opening.future;
        final old = platform.session;
        await scale.disconnect();
        await pairing;
        expect(scale.status, DeviceStatus.idle);
        platform.sendWeights = true;
        await scale.pair(device);
        platform.event('lost', null, token: old);
        platform.event('weight', 300, token: old);
        await Future<void>.delayed(Duration.zero);
        expect(scale.connected, isTrue);
        expect(scale.reading!.grams, 18);
      },
    );

    test('explicit SDK states and command failures reach the app', () async {
      await scale.pair(FoundDevice(id: platform.id, name: platform.name));
      platform.event('timer', {'ms': 500, 'state': 'RUNNING'});
      await Future<void>.delayed(Duration.zero);
      expect(scale.reading!.timerRunning, isTrue);
      expect(scale.reading!.timerMs, 500);
      platform.event('timer', {'ms': 600, 'state': 'STOPPED'});
      await Future<void>.delayed(Duration.zero);
      expect(scale.reading!.timerRunning, isFalse);
      platform.failNextControl = true;
      expect(await scale.send(ScaleCommand.tare), isFalse);
      expect(await scale.send(ScaleCommand.tare), isTrue);
      expect(trace.map((e) => e.$1), contains('acaia.command.error'));
    });
  });
  for (final classic in [false, true]) {
    group('classic=$classic', () {
      late FakeAcaiaBlePlatform platform;
      late AppDatabase db;
      late BleScale scale;
      setUp(() {
        platform = FakeAcaiaBlePlatform(classic: classic);
        UniversalBle.setInstance(platform);
        db = memoryDatabase();
        scale = BleScale(ScaleSettings(db));
      });
      tearDown(() async {
        await scale.disconnect();
        scale.dispose();
        await db.close();
      });
      Future<void> pair() async {
        await scale.pair(FoundDevice(id: platform.id, name: platform.name));
        await Future<void>.delayed(Duration.zero);
      }

      test(
        'discovers and pairs without opening a second GATT connection',
        () async {
          await scale.search();
          await Future<void>.delayed(Duration.zero);
          expect(scale.found.map((d) => d.name), contains(platform.name));
          await pair();
          expect(scale.connected, isTrue);
          expect(scale.reading!.grams, 18);
          expect(scale.reading!.batteryPercent, 73);
          expect(platform.commands, isEmpty);
          expect(platform.events, isEmpty);
          expect(platform.connections, [platform.id]);
          expect(await scale.send(ScaleCommand.tareAndStartTimer), isTrue);
          expect(platform.commands, ['tareAndStartTimer']);
          await scale.forget();
          expect(platform.events, ['sdk.disconnect']);
          expect(await scale.settings.load(), isNull);
        },
      );
      test(
        'clock traffic cannot start or restart a brew; physical Start can',
        () async {
          await pair();
          var now = DateTime(2026, 10, 30);
          final session = BrewScaleSession(scale, clock: () => now);
          addTearDown(session.dispose);
          var starts = 0;
          session
            ..requestStart = (() {
              starts++;
              session.timerStarted(0);
            })
            ..requestStop = ((_) => session.timerStopped());
          Future<void> readings() async {
            await Future<void>.delayed(const Duration(milliseconds: 100));
            now = now.add(const Duration(seconds: 3));
            for (var second = 1; second <= 4; second++) {
              platform.seconds = second;
              platform.emit(second.toDouble());
              await Future<void>.delayed(Duration.zero);
            }
          }

          await readings();
          expect(starts, 0);
          expect(session.recording, isFalse);
          platform.button(8);
          await Future<void>.delayed(Duration.zero);
          expect(starts, 1);
          expect(session.recording, isTrue);
          session.timerStopped();
          await readings();
          expect(starts, 1);
          expect(session.recording, isFalse);
          session.timerReset();
          await readings();
          expect(starts, 1);
          expect(session.recording, isFalse);
          platform.button(8);
          await Future<void>.delayed(Duration.zero);
          expect(starts, 2);
          expect(session.recording, isTrue);
        },
      );
      test(
        'first drip survives a stagnant clock and physical Stop still works',
        () async {
          await pair();
          var now = DateTime(2026, 10, 27);
          final session = BrewScaleSession(scale, clock: () => now);
          addTearDown(session.dispose);
          var stops = 0;
          session
            ..isEspresso = (() => true)
            ..doseGrams = (() => 18)
            ..requestStart = (() => session.timerStarted(0))
            ..requestStop = ((_) {
              stops++;
              session.timerStopped();
            });
          await Future<void>.delayed(const Duration(milliseconds: 100));
          session.waitForDrip();
          await Future<void>.delayed(const Duration(milliseconds: 100));
          platform.seconds = 2;
          platform.emit(0);
          await Future<void>.delayed(Duration.zero);
          expect(session.recording, isFalse);
          for (final g in [0.0, 0.1, 1.2, 1.5, 2.0]) {
            platform.emit(g);
          }
          await Future<void>.delayed(const Duration(milliseconds: 100));
          expect(session.recording, isTrue);
          now = now.add(const Duration(seconds: 3));
          for (var i = 0; i < 5; i++) {
            platform.emit(2);
          }
          await Future<void>.delayed(Duration.zero);
          expect(stops, 0);
          platform.button(10);
          platform.emit(2);
          await Future<void>.delayed(Duration.zero);
          expect(stops, 1);
          expect(session.recording, isFalse);
        },
      );
      test(
        'Acaia classic=$classic manual disconnect cancels pending recovery',
        () async {
          await pair();
          platform.loseConnection();
          await Future<void>.delayed(Duration.zero);
          expect(scale.connected, isFalse);
          expect(scale.reading, isNull);
          await scale.disconnect();
          await Future<void>.delayed(const Duration(milliseconds: 1100));
          expect(platform.connections, [platform.id]);
          platform.grams = 42;
          await scale.connect();
          expect(scale.connected, isTrue);
          expect(scale.reading!.grams, 42);
        },
      );
    });
  }
}

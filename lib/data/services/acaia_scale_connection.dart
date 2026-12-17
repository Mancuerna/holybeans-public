import 'dart:async';

import 'package:flutter/services.dart';
import 'package:holybeans/data/services/ble_link.dart';
import 'package:holybeans/data/services/ble_trace.dart';
import 'package:holybeans/domain/acaia_protocol.dart';
import 'package:holybeans/domain/scale_recording.dart';

/// Adapts the Android SDK's independent flows to HolyBeans scale readings.
class AcaiaScaleConnection implements ManagedBleConnection<ScaleReading> {
  AcaiaScaleConnection({
    required this.id,
    required this.timerRunning,
    this.trace,
  });

  static const _channel = MethodChannel('holybeans/acaia');
  static int _nextSession = 0;
  final int _session = ++_nextSession;
  final String id;
  final BleTrace? trace;
  final _clock = Stopwatch()..start();
  final _flow = AcaiaFlow();
  final _buttons = AcaiaButtons();
  final _ready = Completer<bool>();
  bool _closed = false;
  bool timerRunning;
  double? _grams;
  int? _battery;
  int _timerMs = 0;

  @override
  Future<void> start(
    void Function(ScaleReading) onReading,
    void Function() onLost,
  ) async {
    _channel.setMethodCallHandler((call) async {
      final args = call.arguments as Map;
      if (_closed || args['session'] != _session) return;
      final value = args['value'];
      switch (call.method) {
        case 'lost':
          emitBleTrace(trace, 'acaia.lost', {'error': value});
          if (!_ready.isCompleted) {
            _ready.complete(false);
          } else {
            onLost();
          }
          return;
        case 'weight':
          _grams = (value as num).toDouble();
          _flow.add(_clock.elapsedMilliseconds, _grams!);
        case 'battery':
          _battery = value as int;
        case 'timer':
          final timer = value as Map;
          _timerMs = timer['ms'] as int;
          // Pearl reports elapsed time even after Stop. Never infer a press.
          if (timer['state'] case final String state) {
            timerRunning = state == 'RUNNING';
          }
        case 'packet':
          final bytes = value as Uint8List;
          if (trace != null) {
            emitBleTrace(trace, 'notification.raw', {'bytes': bleHex(bytes)});
          }
          for (final button in _buttons.add(bytes)) {
            timerRunning = button == AcaiaButton.start;
            if (button == AcaiaButton.reset) _timerMs = 0;
            _publish(onReading);
          }
          return;
        default:
          return;
      }
      _publish(onReading);
    });
    await _channel.invokeMethod<void>('connect', {
      'session': _session,
      'id': id,
    });
    // Allow time for SDK discovery, two GATT attempts and the first weight.
    if (!await _ready.future.timeout(const Duration(seconds: 32))) {
      throw StateError('Acaia disconnected before sending weight');
    }
  }

  void _publish(void Function(ScaleReading) onReading) {
    final grams = _grams;
    if (grams == null || _closed) return;
    if (!_ready.isCompleted) _ready.complete(true);
    onReading(
      ScaleReading(
        grams: grams,
        flowGramsPerSecond: _flow.value,
        timerMs: _timerMs,
        timerRunning: timerRunning,
        batteryPercent: _battery,
      ),
    );
  }

  Future<bool> send(ScaleCommand command) async {
    if (_closed || _grams == null) return false;
    try {
      final sent = await _channel.invokeMethod<bool>('command', {
        'session': _session,
        'command': command.name,
      });
      if (_closed || sent != true) return false;
      if (command == ScaleCommand.tare ||
          command == ScaleCommand.tareAndStartTimer) {
        _flow.reset();
      }
      if (command == ScaleCommand.resetTimer ||
          command == ScaleCommand.tareAndStartTimer) {
        _timerMs = 0;
      }
      if (command != ScaleCommand.tare) {
        timerRunning =
            command == ScaleCommand.startTimer ||
            command == ScaleCommand.tareAndStartTimer;
      }
      return true;
    } on Object catch (error) {
      emitBleTrace(trace, 'acaia.command.error', {'error': error.toString()});
      return false;
    }
  }

  @override
  Future<void> close() async {
    _closed = true;
    if (!_ready.isCompleted) _ready.complete(false);
    if (_session == _nextSession) _channel.setMethodCallHandler(null);
    await _channel.invokeMethod<void>('disconnect', {'session': _session});
  }
}

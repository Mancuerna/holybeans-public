import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_scale_ble_platform.dart';

/// Universal BLE handles the device picker. The SDK channel owns the link.
class FakeAcaiaBlePlatform extends FakeScaleBlePlatform {
  FakeAcaiaBlePlatform({this.classic = false}) {
    _messenger.setMockMethodCallHandler(_channel, _handle);
  }

  static const _channel = MethodChannel('holybeans/acaia');
  final _messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final bool classic;
  bool respond = true;
  bool sendWeights = true;
  int session = 0;
  final commands = <String>[];
  final connections = <String>[];
  final opening = Completer<void>();
  @override
  String get id => 'ACAIA-TEST';
  @override
  String get name => classic ? 'PROCHBT001' : 'PEARL-TEST';

  Future<Object?> _handle(MethodCall call) async {
    final args = call.arguments as Map;
    if (call.method == 'connect') {
      session = args['session'] as int;
      connections.add(args['id'] as String);
      if (!opening.isCompleted) opening.complete();
      if (!respond) {
        loseConnection();
      } else {
        event('battery', 73);
        if (sendWeights) emit(grams);
      }
      return null;
    }
    if (args['session'] != session) return false;
    if (call.method == 'disconnect') {
      events.add('sdk.disconnect');
      return null;
    }
    if (call.method != 'command') throw MissingPluginException();
    final command = args['command'] as String;
    commands.add(command);
    if (failNextControl) {
      failNextControl = false;
      throw PlatformException(code: 'acaia');
    }
    if (command == 'resetTimer' || command == 'tareAndStartTimer') seconds = 0;
    if (command == 'tare' || command == 'tareAndStartTimer') {
      tareCount++;
      emit(0);
    }
    return true;
  }

  void event(String method, Object? value, {int? token}) {
    unawaited(
      _messenger.handlePlatformMessage(
        _channel.name,
        _channel.codec.encodeMethodCall(
          MethodCall(method, {'session': token ?? session, 'value': value}),
        ),
        null,
      ),
    );
  }

  void button(int code) => event(
    'packet',
    Uint8List.fromList([239, 221, 12, 3, 8, code, 3 + code, 8]),
  );

  @override
  void emit(double weight, {double flow = 0}) {
    grams = weight;
    event('weight', grams);
    event('timer', {'ms': seconds * 1000, 'state': null});
  }

  void loseConnection() => event('lost', 'connection lost');
}

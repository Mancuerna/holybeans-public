import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/device_feedback.dart';

class FakeFeedback extends DeviceFeedback {
  final sounds = <BrewSound>[];
  bool screenOn = false;

  int get weightCues => sounds.where((cue) => cue == BrewSound.target).length;

  @override
  Future<void> play(BrewSound cue) async => sounds.add(cue);

  @override
  Future<void> keepScreenOn(bool on) async => screenOn = on;
}

List<String> recordBrewSounds() {
  const channel = MethodChannel('holybeans/device');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final sounds = <String>[];
  messenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'brewSound') sounds.add(call.arguments['cue'] as String);
    return null;
  });
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  return sounds;
}

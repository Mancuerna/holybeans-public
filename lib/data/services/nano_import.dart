import 'package:flutter/services.dart';

const nanoChannel = MethodChannel('holybeans/nano');

Future<String> nanoStatus() async {
  try {
    return await nanoChannel.invokeMethod<String>('status') ?? 'unavailable';
  } on MissingPluginException {
    return 'unavailable';
  } on PlatformException {
    return 'unavailable';
  }
}

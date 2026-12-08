import 'package:flutter/services.dart';

const nanoChannel = MethodChannel('holybeans/nano');

Future<String?> nanoStatus() async {
  try {
    return await nanoChannel.invokeMethod<String>('status') ?? 'unknown';
  } on MissingPluginException {
    return null;
  }
}

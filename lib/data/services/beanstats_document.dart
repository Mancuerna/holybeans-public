import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('holybeans/import-folder');

/// Returns a copier so the caller can show progress after the picker closes.
/// Android's file_selector sends the whole document over the platform channel.
Future<Future<void> Function(File)?> pickBeanstatsDocument() async {
  if (Platform.isAndroid) {
    final uri = await _channel.invokeMethod<String>('pickDocument');
    if (uri == null) return null;
    return (File file) => _channel.invokeMethod<void>('copyDocument', {
      'uri': uri,
      'path': file.path,
    });
  }
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Beanstats',
        extensions: ['json'],
        mimeTypes: ['application/json'],
      ),
    ],
  );
  if (file == null) return null;
  return (File target) => file.saveTo(target.path);
}

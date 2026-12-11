import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('holybeans/import-folder');

typedef CopyDocument = Future<void> Function(File);

/// Returns a copier so the caller can show progress after the picker closes.
/// Android's file_selector sends the whole document over the platform channel.
Future<CopyDocument?> pickImportDocument({required bool allowZip}) async {
  if (Platform.isAndroid) {
    final uri = await _channel.invokeMethod<String>('pickDocument', {
      'allowZip': allowZip,
    });
    if (uri == null) return null;
    return (File file) => _channel.invokeMethod<void>('copyDocument', {
      'uri': uri,
      'path': file.path,
    });
  }
  final file = await openFile(
    acceptedTypeGroups: [
      if (allowZip)
        const XTypeGroup(label: 'BeanConqueror', extensions: ['zip', 'json'])
      else
        const XTypeGroup(
          label: 'Beanstats',
          extensions: ['json'],
          mimeTypes: ['application/json'],
        ),
    ],
  );
  if (file == null) return null;
  return (File target) => file.saveTo(target.path);
}

Future<List<XFile>> pickImportAttachments() async {
  if (!Platform.isAndroid) {
    return openFiles(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'BeanConqueror',
          extensions: ['jpg', 'jpeg', 'png', 'webp', 'heic', 'json', 'zip'],
        ),
      ],
    );
  }
  final entries = await _channel.invokeListMethod<Map<Object?, Object?>>(
    'pickAttachments',
  );
  return [
    for (final entry in entries ?? const <Map<Object?, Object?>>[])
      _Attachment(entry['name']! as String, entry['uri']! as String),
  ];
}

// Hold only a URI until an attachment is actually needed.
class _Attachment extends XFile {
  _Attachment(super.path, this.uri);
  final String uri;

  @override
  Future<void> saveTo(String path) =>
      _channel.invokeMethod<void>('copyDocument', {'uri': uri, 'path': path});

  @override
  Future<Uint8List> readAsBytes() async =>
      (await _channel.invokeMethod<Uint8List>('read', {'uri': uri}))!;
}

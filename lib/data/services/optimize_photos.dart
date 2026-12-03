import 'dart:io';
import 'dart:math' as math;

import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/services/journal_lock.dart';
import 'package:holybeans/data/services/photo_resizer.dart';
import 'package:holybeans/data/services/photo_store.dart';

typedef PhotoSavings = ({int count, int bytes, int failed});

Future<PhotoSavings> optimizePhotos(
  PhotoStore store,
  void Function(int, int) progress,
) => JournalLock.withJournalLock(store, () async {
  final names = await store.names();
  var count = 0;
  var bytes = 0;
  var done = 0;
  var failed = 0;
  for (final name in names) {
    final file = store.file(name);
    final temporary = File('${file.path}.resize');
    try {
      final original = await file.readAsBytes();
      final size = await photoDimensions(original);
      if (size == null) throw const FormatException('Unreadable image');
      if (math.max(size.width, size.height) <= photoMaxPixels) continue;
      final resized = await shrinkPhoto(original);
      if (resized.length >= original.length) continue;
      await temporary.writeAsBytes(resized, flush: true);
      if (file.existsSync()) {
        temporary.renameSync(file.path);
        count++;
        bytes += original.length - resized.length;
      }
    } catch (error, stack) {
      reportError(error, stack);
      failed++;
    } finally {
      if (temporary.existsSync()) temporary.deleteSync();
      progress(++done, names.length);
    }
  }
  return (count: count, bytes: bytes, failed: failed);
});

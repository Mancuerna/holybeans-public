import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/optimize_photos.dart';
import 'package:holybeans/data/services/photo_resizer.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:image/image.dart' as img;

void main() {
  test('a file carries the chosen cover and QR stays text only', () {
    const card = SharedBean(name: 'Kenia', roaster: 'Sur');
    final jpeg = img.encodeJpg(img.Image(width: 48, height: 32));
    final decoded = readBeans(encodeBeans([card], photos: {card: jpeg})).single;
    expect(decoded.bean.photo, orderedEquals(jpeg));
    expect(decoded.dropped, isEmpty);
    expect(beanQrText(decoded.bean), beanQrText(card));
    expect(readBeans(encodeBeans([card])).single.bean.photo, isNull);
  });
  test('bad and oversized covers leave the coffee available', () {
    for (final encoded in [
      '%',
      base64Encode([1, 2, 3]),
      base64Encode(img.encodeJpg(img.Image(width: 1025, height: 4))),
    ]) {
      final result = readBeans(
        jsonEncode({'name': 'Coffee', 'photoBase64': encoded}),
      ).single;
      expect(result.bean.photo, isNull);
      expect(result.dropped, contains('photoBase64'));
    }
  });
  test(
    'export keeps a fitting JPEG and shrinks a cover to its budget',
    () async {
      final original = img.encodeJpg(img.Image(width: 1024, height: 640));
      expect(await fitCoverPhoto(original, original.length), same(original));
      final compact = await fitCoverPhoto(original, original.length ~/ 2);
      expect(compact!.length, lessThanOrEqualTo(original.length ~/ 2));
      expect(img.decodeJpg(compact)!.width, lessThan(1024));
    },
  );
  test(
    'batch reduces large photos once and preserves small and unreadable files',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final store = PhotoStore(dir);
      final large = await store.add(
        img.encodeJpg(img.Image(width: 1600, height: 1200)),
      );
      final small = img.encodeJpg(img.Image(width: 200, height: 100));
      final smallName = await store.add(small);
      final bad = await store.add(base64Decode('AQID'));
      final progress = <int>[];
      final result = await optimizePhotos(
        store,
        (done, total) => progress.add(done),
      );
      expect(result.count, 1);
      expect(result.failed, 1);
      expect(progress, [1, 2, 3]);
      expect(img.decodeJpg(await store.file(large).readAsBytes())!.width, 1024);
      expect(await store.file(smallName).readAsBytes(), small);
      expect(await store.file(bad).readAsBytes(), [1, 2, 3]);
      expect((await optimizePhotos(store, (_, _) {})).count, 0);
    },
  );
}

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/roaster_product.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const bean = SharedBean(name: 'Test', roaster: 'Test');
  const product = RoasterProduct(bean, [], null, description: 'Farm Sol');
  tearDown(() => messenger.setMockMethodCallHandler(nanoChannel, null));

  test(
    'skips the model without evidence and stops after a failed download',
    () async {
      final calls = <String>[];
      messenger.setMockMethodCallHandler(nanoChannel, (call) async {
        calls.add(call.method);
        return false;
      });
      final skipped = await suggestNanoFacts(
        const RoasterProduct(bean, [], null),
        NanoAvailability.downloadable,
      );
      expect(skipped.notice, NanoNotice.skipped);
      expect(calls, isEmpty);
      final failed = await suggestNanoFacts(
        product,
        NanoAvailability.downloadable,
      );
      expect(failed.notice, NanoNotice.failed);
      expect(calls, ['download']);
    },
  );

  test('handles device quota without losing the parser result', () async {
    messenger.setMockMethodCallHandler(nanoChannel, (call) async {
      throw PlatformException(code: 'nano_9');
    });
    final result = await suggestNanoFacts(product, NanoAvailability.available);
    expect(result.notice, NanoNotice.failed);
    expect(result.facts, isEmpty);
  });
}

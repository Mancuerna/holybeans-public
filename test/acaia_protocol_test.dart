import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/acaia_protocol.dart';

List<int> event(List<int> records) {
  final body = [records.length + 1, ...records];
  final sum = [0, 0];
  for (var i = 0; i < body.length; i++) {
    sum[i % 2] = (sum[i % 2] + body[i]) & 255;
  }
  return [239, 221, 12, ...body, ...sum];
}

void main() {
  test('picker recognises the SDK names and skips unrelated devices', () {
    for (final name in [
      'acaial',
      'ACAIAM-O SIMULATED',
      'ACAIAP',
      'ACAIAS-P',
      'CINCO',
      'COSMO',
      'INFOS',
      'LUNAR-123',
      'PEARLS',
      'PROCHBT002',
      'PYXIS',
      'UMBRA',
    ]) {
      expect(isAcaiaScaleName(name), isTrue, reason: name);
    }
    expect(isAcaiaScaleName('Lunar Lamp'), isFalse);
    expect(isAcaiaScaleName(null), isFalse);
  });
  test(
    'physical keys survive split frames, acknowledgements and attached clocks',
    () {
      final start = event([11, 0, 224, 8, 8]);
      final stop = event([8, 10, 5, 39, 2, 0, 0, 1, 1, 7, 0, 9, 7]);
      for (var split = 1; split < start.length; split++) {
        final keys = AcaiaButtons();
        expect(keys.add(start.sublist(0, split)), isEmpty);
        expect(
          keys.add([
            ...start.sublist(split),
            ...stop,
            ...event([8, 9]),
          ]),
          [AcaiaButton.start, AcaiaButton.stop, AcaiaButton.reset],
        );
      }
    },
  );
  test(
    'bad checksums, weight bytes and clock updates cannot trigger buttons',
    () {
      final corrupt = event([8, 8]);
      corrupt.last ^= 1;
      final keys = AcaiaButtons();
      expect(
        keys.add([
          1,
          2,
          ...corrupt,
          ...event([5, 8, 8, 0, 0, 1, 0, 7, 0, 8, 8]),
          ...event([8, 10]),
        ]),
        [AcaiaButton.stop],
      );
    },
  );
  test(
    'flow uses fresh weights and resets after tare, weight drop or long gap',
    () {
      final flow = AcaiaFlow()
        ..add(0, 0)
        ..add(200, 1)
        ..add(400, 2);
      expect(flow.value, 5);
      flow.reset();
      flow.add(600, 0);
      expect(flow.value, 0);
      flow.add(2600, 2);
      expect(flow.value, 0);
      flow.add(2800, 4);
      expect(flow.value, 10);
      flow.add(3000, 0);
      expect(flow.value, 0);
    },
  );
}

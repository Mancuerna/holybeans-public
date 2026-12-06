import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/domain/flow_guide.dart';
import 'package:holybeans/domain/profile_sync.dart';

GuidePoint point(int ms, double value, {bool gap = false}) =>
    (elapsedMs: ms, value: value, breakBefore: gap);

void main() {
  final profile = ExtractionProfile.example('p', 'Test').copyWith(
    pressure: [point(0, 0), point(2000, 2), point(5000, 2)],
    flow: [point(0, 0), point(2000, 0), point(3000, 1)],
  );
  test('locks both guides to the first confirmed pressure onset', () {
    final sync = ProfileSync(profile);
    final bars = [point(1000, .4), point(1100, 0), point(1400, .3)];
    void observe() =>
        sync.observe(pressureConnected: true, pressure: bars, flow: []);
    observe();
    expect(sync.event, isNull);
    bars.add(point(1700, .7, gap: true));
    observe();
    expect(sync.event, isNull);
    bars.add(point(2000, 1));
    observe();
    expect(sync.event, ProfileSyncEvent.pressure);
    expect(sync.offsetMs, 1400);
    bars.clear();
    observe();
    expect(sync.offsetMs, 1400);
  });

  test('scale alone aligns earlier flow and clips the reference at zero', () {
    final sync = ProfileSync(profile)
      ..observe(
        pressureConnected: false,
        pressure: [],
        flow: [point(1000, .2), point(1500, .2)],
      );
    expect(sync.event, ProfileSyncEvent.flow);
    expect(sync.offsetMs, -1200);
    expect(
      shiftedReference(profile, profile.pressure, sync.offsetMs).first.value,
      closeTo(1.2, .0001),
    );
    expect(profile.pressure.first.value, 0);
  });

  test('low pressure selects flow and an interrupted drip stays unaligned', () {
    final sync = ProfileSync(
      profile.copyWith(pressure: [point(0, .5), point(5000, 1)]),
    );
    final flow = [point(100, 1), point(500, 0), point(800, 1)];
    sync.observe(
      pressureConnected: true,
      pressure: profile.pressure,
      flow: flow,
    );
    expect(sync.event, isNull);
    flow.add(point(1300, 1));
    sync.observe(
      pressureConnected: true,
      pressure: profile.pressure,
      flow: flow,
    );
    expect(sync.event, ProfileSyncEvent.flow);
  });
}

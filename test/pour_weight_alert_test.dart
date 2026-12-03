import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/pour_weight_alert.dart';

import 'helpers/pour_alert_flow.dart';

void main() {
  testWidgets(
    'a folded water plan sounds once per target at 4 g/s',
    exercisePourAlerts,
  );
  test('the remaining grams at the cue adapt to the latest flow', () {
    final alert = PourWeightAlert()..configure([100, 150]);
    expect(alert.sample(85, 8), false);
    expect(alert.sample(89.9, 8), false);
    expect(alert.sample(90, 8), true);
    expect(alert.sample(140, 2), false);
    expect(alert.sample(147.4, 2), false);
    expect(alert.sample(147.5, 2), true);
  });
  test('resume, invalid flow, noisy readings and recipe changes do not replay goals', () {
    final alert = PourWeightAlert()..configure([100, 150, 200]);
    expect(alert.sample(96, 6), false);
    expect(alert.sample(97, 6), true);
    expect(alert.sample(96, 6), false);
    alert.interrupt();
    expect(alert.sample(151, 6), false);
    expect(alert.sample(199, null), false);
    expect(alert.sample(199.1, 0), false);
    expect(alert.sample(199.5, 1), true);
    alert.reset();
    expect(alert.sample(0, null), false);
    expect(alert.sample(98, 4), true);
    alert.configure([60, 120]);
    expect(alert.sample(100, 5), false);
    expect(alert.sample(119, 2), true);
  });
}

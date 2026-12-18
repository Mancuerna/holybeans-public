import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/filter_brew_progress.dart';
import 'package:holybeans/domain/pour_plan.dart';
import 'package:holybeans/domain/shot_curve.dart';

void main() {
  test('step progress follows cumulative targets with the chart tolerance', () {
    final plan = PourPlan(
      doseGrams: 20,
      ratio: 12.5,
      blooms: const [BloomStep(doseMultiple: 2, waitSeconds: 30)],
    );
    FilterPourProgress at(double? grams) => FilterPourProgress(plan, grams);
    expect(at(null).next!.kind, PourStepKind.bloom);
    expect(at(39.4).remaining, closeTo(.6, .001));
    expect(at(39.5).next!.targetGrams, 110);
    expect(at(39.5).fraction, 0);
    expect(at(145).fraction, .5);
    expect(at(153.2).remaining, closeTo(26.8, .001));
    expect(at(253).next, isNull);
    expect(at(253).fraction, 1);
  });

  test(
    'rest time excludes earlier pours, lifted drippers and missing readings',
    () {
      int? rest(List<double> weights, {List<int>? times}) {
        final curve = ShotCurve(
          timesMs: times ?? [for (var i = 0; i < weights.length; i++) i * 1000],
          flow: const [],
          weight: weights,
        );
        return FilterBrewProgress(pouredGrams: recordedWaterGrams(curve))
            .restSeconds(curve);
      }

      expect(rest([0, 0, 0, 0]), isNull);
      expect(rest([0, 50, 50, 50]), isNull);
      expect(rest([0, 50, 50, 50.1, 50]), 3);
      expect(rest([0, 50, 50, 50, 50, 54]), isNull);
      expect(rest([200, 200, 200, 200, -30]), isNull);
      expect(rest([200, 200, 200], times: [0, 1000, 6000]), isNull);
    },
  );

  test('ratios and water remaining follow recorded water and the target', () {
    final progress = FilterBrewProgress(
      pouredGrams: 281,
      doseGrams: 18,
      targetWaterGrams: 300,
    );
    expect(progress.currentRatio, closeTo(15.611, 0.001));
    expect(progress.targetRatio, closeTo(16.667, 0.001));
    expect(progress.remainingGrams, 19);
    expect(progress.excessGrams, 0);
  });

  test('excess water does not become negative remaining water', () {
    final progress = FilterBrewProgress(
      pouredGrams: 310,
      doseGrams: 20,
      targetWaterGrams: 300,
    );
    expect(progress.remainingGrams, 0);
    expect(progress.excessGrams, 10);
    expect(progress.currentRatio, 15.5);
    expect(progress.targetRatio, 15);
  });

  test('missing or invalid dose, target and measurements stay unknown', () {
    final progress = FilterBrewProgress(
      pouredGrams: double.nan,
      doseGrams: 0,
      targetWaterGrams: double.infinity,
    );
    expect(progress.pouredGrams, isNull);
    expect(progress.currentRatio, isNull);
    expect(progress.targetRatio, isNull);
    expect(progress.remainingGrams, isNull);
    expect(FilterBrewProgress(targetWaterGrams: 300).remainingGrams, 300);
  });

  test('lifting the dripper keeps the maximum valid water recorded', () {
    final curve = ShotCurve(
      timesMs: const [0, 100, 200, 300],
      flow: const [],
      weight: const [0, 281, -120, double.nan],
    );
    expect(recordedWaterGrams(curve), 281);
    expect(recordedWaterGrams(null), isNull);
  });
}

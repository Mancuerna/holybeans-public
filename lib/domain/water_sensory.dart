import 'package:holybeans/domain/water_chemistry.dart';

/// Qualitative comparison aids, not calibrated predictions of cup scores.
/// KH is a proxy for buffering. The body and clarity scales are exploratory
/// tasting prompts based on mineral load, not independent measurements.
class WaterSensory {
  const WaterSensory._(this.acidity, this.body, this.clarity);

  static WaterSensory? estimate(WaterComposition water) {
    final gh = water.gh;
    final kh = water.kh;
    if (gh == null ||
        kh == null ||
        water.conflictingGh ||
        (gh == 0 && kh == 0)) {
      return null;
    }
    // Five broad bands centred around GH 80, KH 40. Bound contributions
    // separately so an extreme KH cannot dominate the combined indicator.
    int band(double value, double step) => (value / step).round().clamp(0, 4);
    final hardness = band(gh, 40);
    final buffer = band(kh, 20);
    return WaterSensory._(
      5 - buffer,
      1 + hardness,
      5 - ((hardness + buffer) / 2).round(),
    );
  }

  final int acidity;
  final int body;
  final int clarity;
}

import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/domain/flow_guide.dart';

enum ProfileSyncEvent {
  pressure(.3, 300),
  flow(.2, 500);

  const ProfileSyncEvent(this.threshold, this.holdMs);
  final double threshold;
  final int holdMs;

  // Profile knots describe linear ramps. Live traces must confirm the
  // threshold with actual readings in the same uninterrupted segment.
  int? onset(List<GuidePoint> points, {bool reference = false}) {
    int? start;
    GuidePoint? previous;
    for (final p in points) {
      final a = p.breakBefore ? null : previous;
      if (a == null) start = null;
      int crossing() =>
          a!.elapsedMs +
          ((p.elapsedMs - a.elapsedMs) *
                  (threshold - a.value) /
                  (p.value - a.value))
              .round();
      if (p.value >= threshold) {
        start ??= reference && a != null && a.value < threshold
            ? crossing()
            : p.elapsedMs;
        if (p.elapsedMs - start >= holdMs) return start;
      } else {
        if (reference &&
            start != null &&
            a != null &&
            crossing() - start >= holdMs) {
          return start;
        }
        start = null;
      }
      previous = p;
    }
    return null;
  }
}

class ProfileSync {
  ProfileSync(this.profile);
  final ExtractionProfile profile;
  late final pressureStart = profile.pressure.any((p) => p.value >= 1.5)
      ? ProfileSyncEvent.pressure.onset(profile.pressure, reference: true)
      : null;
  late final flowStart = ProfileSyncEvent.flow.onset(
    profile.flow,
    reference: true,
  );
  ProfileSyncEvent? event;
  int offsetMs = 0;

  void observe({
    required bool pressureConnected,
    required List<GuidePoint> pressure,
    required List<GuidePoint> flow,
  }) {
    if (!profile.smartSync || event != null) return;
    final usePressure = pressureConnected && pressureStart != null;
    final anchor = usePressure ? pressureStart : flowStart;
    if (anchor == null) return;
    final candidate = usePressure
        ? ProfileSyncEvent.pressure
        : ProfileSyncEvent.flow;
    final measured = candidate.onset(usePressure ? pressure : flow);
    if (measured == null) return;
    event = candidate;
    offsetMs = measured - anchor;
  }
}

List<GuidePoint> shiftedReference(
  ExtractionProfile profile,
  List<GuidePoint> points,
  int offsetMs,
) {
  if (offsetMs == 0) return points;
  return [
    if (offsetMs < 0 && !points.any((p) => p.elapsedMs == -offsetMs))
      if (profile.targetAt(points, -offsetMs) case final value?)
        (elapsedMs: 0, value: value, breakBefore: false),
    for (final p in points)
      if (p.elapsedMs + offsetMs >= 0)
        (
          elapsedMs: p.elapsedMs + offsetMs,
          value: p.value,
          breakBefore: p.breakBefore,
        ),
  ];
}

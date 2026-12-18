part of 'brew_monitor.dart';

/// The ordinary filter recording has no scheduled steps. Advance the display
/// from the water actually poured, keeping pauses independent of the timer.
_MonitorReadings _filterReadings(
  BuildContext context,
  BrewFormModel model,
  ShotCurve? curve,
  bool finished,
) {
  final s = AppLocalizations.of(context);
  final locale = regionalLocale.toString();
  final format = NumberFormat('0.#', locale);
  final progress = FilterBrewProgress(
    pouredGrams: model.scaleSession!.pouredGrams,
    doseGrams: parseNumber(model.draft.dose.text),
    targetWaterGrams: model.shows(BrewParameter.water)
        ? model.devices.filterWaterTarget
        : null,
  );
  final plan = model.filterWaterPlan;
  final pours = plan == null
      ? null
      : FilterPourProgress(plan, progress.pouredGrams);
  final next = pours?.next;
  final target = progress.targetWaterGrams;
  final poured = progress.pouredGrams ?? 0;
  final excess = progress.excessGrams ?? 0;
  final rest = model.timer.running ? progress.restSeconds(curve) : null;
  final draining = rest != null && target != null && poured >= target - .5;
  final ratio = model.shows(BrewParameter.ratio)
      ? _ratioMetric(s, progress.currentRatio)
      : null;
  final title = [
    model.methodName.isEmpty ? s.styleFilter : model.methodName,
    if (progress.doseGrams case final dose?) '${format.format(dose)} g',
  ].join('  ·  ');
  final stepName = next == null
      ? null
      : next.kind == PourStepKind.bloom
      ? s.bloomNumber(next.number)
      : s.pourStepPour(next.number, plan!.pours);

  Widget? phase() {
    if (finished || draining || (plan != null && next == null)) {
      final goal = progress.targetRatio;
      if (ratio == null || goal == null) return null;
      return Text(
        '${s.filterTargetRatio}  1:${formatBrewRatioMultiplier(goal, locale)}',
      );
    }
    if (stepName == null) return Text(s.monitorFreePour);
    return Text(rest == null ? stepName : s.monitorPause);
  }

  Widget? metric() {
    if (draining) {
      return _Metric(
        label: s.monitorDrawdown,
        value: formatDuration(rest).padLeft(5, '0'),
      );
    }
    if (!finished && next != null) {
      return rest == null
          ? _Metric(
              label: s.monitorRemaining,
              value:
                  '${NumberFormat("0.0", locale).format(pours!.remaining)} g',
            )
          : _Metric(
              label: s.monitorNext,
              value: '${format.format(next.targetGrams)} g',
            );
    }
    return ratio;
  }

  String? weightDetail() {
    if (excess > 0) return '${s.filterWaterOver}  ${format.format(excess)} g';
    if (!finished && next != null) {
      if (rest != null) return stepName;
      return s.pourTo(format.format(next.targetGrams));
    }
    if (target == null) return null;
    if (!finished && poured < target - .5) {
      return '${s.monitorRemaining}  ${format.format(progress.remainingGrams)} g';
    }
    return '${s.waterTarget}  ${format.format(target)} g';
  }

  final detail = weightDetail();
  return _MonitorReadings(
    title: target == null ? title : '$title → ${format.format(target)} g',
    timeDetail: phase(),
    weightDetail: detail == null ? null : Text(detail),
    metric: metric(),
    hasPlan: pours != null,
    stage: pours == null ? null : _PourStages(progress: pours),
    progress: !finished && pours != null
        ? pours.fraction
        : target == null
        ? null
        : (poured / target).clamp(0, 1),
    target: pours == null ? target : null,
    targets: pours != null && model.waterTargets.visible
        ? filterWaterTargets(s, pours)
        : const [],
  );
}

class _PourStages extends StatelessWidget {
  const _PourStages({required this.progress});
  final FilterPourProgress progress;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final next = progress.next;
    return FractionallySizedBox(
      widthFactor: .82,
      child: Row(
        children: [
          for (final step in progress.steps)
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 1),
                decoration: BoxDecoration(
                  color: step == next
                      ? colors.primary
                      : next == null || step.targetGrams < next.targetGrams
                      ? colors.onSurface
                      : colors.outlineVariant,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

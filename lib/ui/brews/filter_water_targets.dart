import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/domain/filter_brew_progress.dart';
import 'package:holybeans/domain/pour_plan.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/water_target_visibility.dart';
import 'package:holybeans/ui/brews/weight_targets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:intl/intl.dart';

/// Both plots use cumulative water, but a bloom ratio uses only its own water.
List<WeightTarget> filterWaterTargets(
  AppLocalizations s,
  FilterPourProgress progress,
) {
  final format = NumberFormat('0.##', regionalLocale.toString());
  String label(PourStep step) {
    final name = step.kind == PourStepKind.bloom
        ? '${s.bloomNumber(step.number)} · 1:${format.format(step.addGrams / progress.plan.doseGrams)}'
        : s.waterPlanPour(step.number);
    return '$name · ${format.format(step.targetGrams)} g';
  }

  return [
    for (final step in progress.steps)
      WeightTarget(
        grams: step.targetGrams,
        label: label(step),
        active: step == progress.next,
      ),
  ];
}

class FilterWaterTargets extends StatelessWidget {
  const FilterWaterTargets({
    super.key,
    required this.plan,
    required this.poured,
    required this.builder,
    required this.visibility,
  });
  final PourPlan plan;
  final double? poured;
  final Widget Function(List<WeightTarget>) builder;
  final WaterTargetVisibility visibility;

  @override
  Widget build(BuildContext context) {
    unawaited(visibility.loaded);
    final s = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: visibility,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    s.waterTargetsShow,
                    style: Theme.of(context).textTheme.labelLarge,
                  ),
                ),
                Switch(
                  key: const ValueKey('water-targets-toggle'),
                  value: visibility.visible,
                  onChanged: visibility.saving
                      ? null
                      : (v) => visibility.change(context, v),
                ),
              ],
            ),
          ),
          builder(
            visibility.visible
                ? filterWaterTargets(s, FilterPourProgress(plan, poured))
                : const [],
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/data/preferences/brew_monitor_settings.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/filter_brew_progress.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_monitor.dart';
import 'package:holybeans/ui/brews/brew_scale_session.dart';
import 'package:holybeans/ui/brews/espresso_brew_readout.dart';
import 'package:holybeans/ui/brews/extraction_chart.dart';
import 'package:holybeans/ui/brews/filter_brew_readout.dart';
import 'package:holybeans/ui/brews/filter_water_targets.dart';
import 'package:holybeans/ui/brews/weight_targets.dart';
import 'package:holybeans/ui/core/form_widgets.dart';

/// Recording controls, live curve and progress for the brew being prepared.
class BrewWeightChart extends StatefulWidget {
  const BrewWeightChart({super.key, required this.model});

  final BrewFormModel model;

  @override
  State<BrewWeightChart> createState() => _BrewWeightChartState();
}

class _BrewWeightChartState extends State<BrewWeightChart> {
  BrewFormModel get model => widget.model;
  BrewMonitorMode get _mode => model.services.brewMonitor.mode;
  Route<void>? _monitor;
  bool? _landscape;
  late bool _running;

  @override
  void initState() {
    super.initState();
    _running = model.timer.running;
    model.timer.addListener(_timerChanged);
  }

  @override
  void didUpdateWidget(BrewWeightChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model == model) return;
    oldWidget.model.timer.removeListener(_timerChanged);
    _running = model.timer.running;
    model.timer.addListener(_timerChanged);
  }

  @override
  void dispose() {
    model.timer.removeListener(_timerChanged);
    super.dispose();
  }

  // React only to transitions. A manual minimize must survive timer ticks,
  // scale readings and rebuilds until the next rotation or start.
  void _timerChanged() {
    if (_running == model.timer.running) return;
    _running = model.timer.running;
    if (_running && _mode != BrewMonitorMode.manual) {
      _scheduleMonitor(starting: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    final previous = _landscape;
    _landscape = landscape;
    if (_mode == BrewMonitorMode.rotate &&
        previous != null &&
        previous != landscape) {
      _scheduleMonitor(starting: false);
    }
  }

  void _scheduleMonitor({required bool starting}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_mode == BrewMonitorMode.rotate && _landscape != true) {
        // Never pop the form or a dialog above the monitor.
        if (!starting && _monitor?.isCurrent == true) {
          Navigator.of(context).pop();
        }
        return;
      }
      final session = model.scaleSession;
      if (session == null || session.assistantOpen) return;
      if (!session.recording && (starting || session.curve == null)) return;
      unawaited(_expand(automatic: true));
    });
  }

  Future<void> _expand({bool automatic = false}) async {
    if (_monitor != null || ModalRoute.of(context)?.isCurrent != true) return;
    FocusScope.of(context).unfocus();
    final brew = model;
    final route = automatic
        ? PageRouteBuilder<void>(
            transitionDuration: Duration.zero,
            reverseTransitionDuration: Duration.zero,
            pageBuilder: (_, _, _) => BrewMonitor(model: brew),
          )
        : MaterialPageRoute<void>(builder: (_) => BrewMonitor(model: brew));
    _monitor = route;
    await Navigator.of(context).push(route);
    _monitor = null;
  }

  @override
  Widget build(BuildContext context) {
    final scale = model.scaleSession;
    if (scale == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: scale,
      builder: (context, _) => _liveChart(context, scale),
    );
  }

  Widget _liveChart(BuildContext context, BrewScaleSession scale) {
    // The full-screen route prepares its own plot. Keep the form mounted
    // without preparing a second curve for every device notification.
    final active = TickerMode.valuesOf(context).enabled;
    return ListenableBuilder(
      listenable: Listenable.merge([
        if (active && scale.recording) scale.scale,
        if (active) model.timer,
        model.draft.firstDrip,
        model.draft.dose,
        model.draft.water,
        model.draft.pours,
        if (active && model.isEspresso && model.pressureSession != null)
          model.pressureSession!.sensor,
      ]),
      builder: (context, _) {
        if (!scale.scale.connected && scale.curve == null) {
          return const SizedBox.shrink();
        }
        final s = AppLocalizations.of(context);
        final firstDrip = int.tryParse(model.draft.firstDrip.text);
        final plan = model.filterWaterPlan;
        Widget chart(List<WeightTarget> targets) => ExtractionChart(
          key: const ValueKey('scale-live-chart'),
          weightTargets: targets,
          curve: model.devices.curve ?? emptyWeightCurve,
          flowUnit: 'g/s',
          live: scale.recording,
          height: 180,
          replayable: false,
          showReadout: model.isEspresso,
          showFlowStatistics: model.isEspresso,
          targetWeightGrams:
              model.isEspresso && model.shows(BrewParameter.ratio)
              ? model.espressoTargetGrams
              : null,
          firstDripMs: firstDrip == null ? null : firstDrip * 1000,
          onExpand: _expand,
          action: model.timerAtWaterPlan
              ? null
              : FilledButton.tonalIcon(
                  key: const ValueKey('chart-timer-toggle'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: model.timer.running
                      ? model.timer.stop
                      : !model.timer.canStart
                      ? null
                      : model.timer.toggle,
                  icon: Icon(
                    model.timer.running
                        ? Icons.stop_rounded
                        : Icons.play_arrow_rounded,
                  ),
                  label: Text(model.timer.running ? s.stopTimer : s.startTimer),
                ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan != null)
              FilterWaterTargets(
                visibility: model.waterTargets,
                plan: plan,
                poured: scale.pouredGrams,
                builder: chart,
              )
            else
              chart(const []),
            if (model.isEspresso) ...[
              const SizedBox(height: 8),
              EspressoBrewReadout(
                grams: scale.beverageGrams,
                doseGrams: parseNumber(model.draft.dose.text),
                targetGrams: model.espressoTargetGrams,
                targetRatio: model.espressoTargetRatio,
                showRatio: model.shows(BrewParameter.ratio),
              ),
            ],
            if (!model.isEspresso) ...[
              const SizedBox(height: 8),
              FilterBrewReadout(
                showRatio: model.shows(BrewParameter.ratio),
                showTarget: model.shows(BrewParameter.water),
                progress: FilterBrewProgress(
                  pouredGrams: scale.pouredGrams,
                  doseGrams: parseNumber(model.draft.dose.text),
                  targetWaterGrams: model.devices.filterWaterTarget,
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

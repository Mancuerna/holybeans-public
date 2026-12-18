import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_ratio.dart';
import 'package:holybeans/domain/filter_brew_progress.dart';
import 'package:holybeans/domain/pour_plan.dart';
import 'package:holybeans/domain/scale_recording.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_scale_reset_button.dart';
import 'package:holybeans/ui/brews/brew_scale_wait_button.dart';
import 'package:holybeans/ui/brews/extraction_chart.dart';
import 'package:holybeans/ui/brews/filter_water_targets.dart';
import 'package:holybeans/ui/brews/weight_targets.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:intl/intl.dart';

part 'filter_monitor.dart';

/// A second view of the form's recording. Popping this route never stops the timer
/// or the devices, including when the scale is waiting for the first drop.
class BrewMonitor extends StatelessWidget {
  const BrewMonitor({super.key, required this.model});

  final BrewFormModel model;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Theme.of(context).colorScheme.surfaceContainerLowest,
    body: SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          // Also works on a portrait-locked phone. Do not change the app's
          // preferred orientation or rotate the form behind the monitor.
          final rotate = bounds.maxHeight > bounds.maxWidth;
          final size = rotate ? bounds.biggest.flipped : bounds.biggest;
          return RotatedBox(
            quarterTurns: rotate ? 1 : 0,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: SizedBox(
                width: math.max(500, size.width),
                height: math.max(264, size.height),
                child: _panel(),
              ),
            ),
          );
        },
      ),
    ),
  );

  Widget _panel() {
    final session = model.scaleSession!;
    return ListenableBuilder(
      listenable: Listenable.merge([
        session,
        model.timer,
        model.draft.dose,
        if (model.isEspresso)
          model.draft.firstDrip
        else ...[
          model.draft.water,
          model.draft.pours,
          model.waterTargets,
        ],
      ]),
      builder: (context, _) {
        // Keep the result still when the cup is removed or pressure falls.
        final measuring = model.timer.running || session.curve == null;
        return ListenableBuilder(
          listenable: Listenable.merge([
            if (measuring) session.scale,
            if (measuring && model.isEspresso) ?model.pressureSession?.sensor,
          ]),
          builder: (context, _) => _recording(context),
        );
      },
    );
  }

  Widget _recording(BuildContext context) {
    final session = model.scaleSession!;
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final timer = model.timer;
    final scale = session.scale;
    final curve = model.devices.curve;
    final finished = !timer.running && curve != null;
    final espresso = model.isEspresso;
    final poured = espresso ? session.beverageGrams : session.pouredGrams;
    final grams =
        poured ??
        (!timer.running && scale.connected ? scale.reading?.grams : null);
    final data = espresso
        ? _espresso(context, grams, finished)
        : _filterReadings(context, model, curve, finished);
    final locale = regionalLocale.toString();
    final number = NumberFormat('0.0', locale);
    String value(double? v) =>
        v == null || !v.isFinite ? '—' : number.format(v);
    String status() {
      if (!scale.connected) return s.toastScaleDisconnected;
      if (session.startFailed) return s.scaleStartFailed;
      if (session.waitingForDrip) return s.scaleWaitingDrip;
      if (session.recording) return s.scaleRecording;
      return finished ? s.brewRecorded : s.toastScaleConnected;
    }

    final flow = finished
        ? curve.peakOf(CurveSeries.flow)
        : session.hasRecentFlowReading
        ? curve?.flow.lastOrNull
        : null;

    final title = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Row(
        children: [
          Text(data.title, style: theme.textTheme.titleMedium),
          const SizedBox(width: 14),
          Icon(
            session.recording
                ? Icons.fiber_manual_record
                : Icons.scale_outlined,
            size: session.recording ? 12 : 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Text(status()),
        ],
      ),
    );

    Widget panel(Widget controls, Widget plot) => Column(
      children: [
        Row(
          children: [
            IconButton(
              key: const ValueKey('minimize-extraction'),
              tooltip: s.minimizeExtraction,
              icon: const Icon(Icons.fullscreen_exit_rounded),
              onPressed: () => Navigator.pop(context),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, bounds) => Row(
                  children: [
                    Expanded(child: title),
                    const SizedBox(width: 8),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: bounds.maxWidth * .55,
                      ),
                      child: controls,
                    ),
                    const SizedBox(width: 8),
                  ],
                ),
              ),
            ),
            if (data.hasPlan)
              IconButton(
                key: const ValueKey('monitor-water-targets'),
                tooltip: model.waterTargets.visible
                    ? s.waterTargetsHide
                    : s.waterTargetsShow,
                icon: Icon(
                  model.waterTargets.visible
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
                onPressed: model.waterTargets.saving
                    ? null
                    : () => model.waterTargets.change(
                        context,
                        !model.waterTargets.visible,
                      ),
              ),
            if (!timer.running && !session.waitingForDrip) ...[
              if (!finished)
                IconButton(
                  key: const ValueKey('monitor-tare'),
                  tooltip: s.scaleTare,
                  icon: const Icon(Icons.exposure_zero),
                  onPressed: scale.connected && !session.resetting
                      ? () => scale.send(ScaleCommand.tare)
                      : null,
                ),
              BrewScaleResetButton(session: session, timer: timer),
            ],
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              Expanded(
                flex: 23,
                child: _Reading(
                  label: s.time,
                  value: formatDuration(timer.elapsedSeconds).padLeft(5, '0'),
                  detail: data.timeDetail,
                  indicator: data.stage,
                ),
              ),
              Expanded(flex: 54, child: plot),
              Expanded(
                flex: 23,
                child: _Reading(
                  label: '${espresso ? s.espressoInCup : s.water} · g',
                  value: value(grams),
                  detail: data.weightDetail,
                  progress: data.progress,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        SizedBox(
          height: 56,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Expanded(
                child: _Metric(
                  label: s.curveFlow,
                  color: curveSeriesColor(context, CurveSeries.flow),
                  value: '${value(flow)} g/s',
                  peak: finished,
                ),
              ),
              if (espresso &&
                  !timer.running &&
                  timer.elapsedSeconds == 0 &&
                  !finished)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: BrewScaleWaitButton(session: session),
                  ),
                ),
              if (!session.waitingForDrip)
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: _action(context, finished),
                  ),
                ),
              Expanded(child: data.metric ?? const SizedBox.shrink()),
            ],
          ),
        ),
      ],
    );

    return ExtractionChart(
      key: const ValueKey('monitor-chart'),
      curve: curve ?? emptyWeightCurve,
      live: session.recording,
      flowUnit: 'g/s',
      monitorWindow: espresso ? MonitorWindow.espresso : MonitorWindow.filter,
      monitorLayout: panel,
      replayable: false,
      showReadout: false,
      firstDripMs: data.firstDripMs,
      targetWeightGrams: data.target,
      weightTargets: data.targets,
    );
  }

  _MonitorReadings _espresso(
    BuildContext context,
    double? grams,
    bool finished,
  ) {
    final s = AppLocalizations.of(context);
    final timer = model.timer;
    final sensor = model.pressureSession?.sensor;
    final pressure = finished ? model.pressureSession?.peakBar : sensor?.bar;
    final target = model.shows(BrewParameter.ratio)
        ? model.espressoTargetGrams
        : null;
    final drip = model.shows(BrewParameter.firstDrip)
        ? int.tryParse(model.draft.firstDrip.text)
        : null;
    final locale = regionalLocale.toString();
    return _MonitorReadings(
      title: s.styleEspresso,
      firstDripMs: drip == null ? null : drip * 1000,
      target: target,
      timeDetail: !model.shows(BrewParameter.firstDrip)
          ? null
          : timer.running && drip == null
          ? TextButton(
              key: const ValueKey('monitor-first-drip'),
              onPressed: () =>
                  model.draft.firstDrip.text = '${timer.elapsedSeconds}',
              child: Text(s.firstDrip),
            )
          : Text('${s.firstDrip}  ${drip == null ? "—" : "$drip s"}'),
      weightDetail: target == null
          ? null
          : Text(
              '${s.waterTarget}  ${NumberFormat("0.#", locale).format(target)} g',
            ),
      progress: target == null
          ? null
          : ((model.scaleSession!.beverageGrams ?? 0) / target).clamp(0, 1),
      metric: sensor?.connected == true || pressure != null
          ? _Metric(
              label: s.curvePressure,
              value:
                  '${pressure == null || !pressure.isFinite ? "—" : NumberFormat("0.0", locale).format(pressure)} bar',
              color: curveSeriesColor(context, CurveSeries.pressure),
              peak: finished,
            )
          : target == null
          ? null
          : _ratioMetric(
              s,
              filterRecipeRatio(parseNumber(model.draft.dose.text), grams),
            ),
    );
  }

  Widget _action(BuildContext context, bool finished) {
    final s = AppLocalizations.of(context);
    final timer = model.timer;
    final (label, icon, action) = switch ((timer.running, finished)) {
      (true, _) => (s.stopTimer, Icons.stop_rounded, timer.stop),
      (_, true) => (
        s.menuDone,
        Icons.check_rounded,
        () => Navigator.pop(context),
      ),
      _ => (
        s.startTimer,
        Icons.play_arrow_rounded,
        timer.canStart && model.scaleSession!.scale.connected
            ? timer.toggle
            : null,
      ),
    };
    return FilledButton.icon(
      key: const ValueKey('monitor-timer'),
      style: FilledButton.styleFrom(minimumSize: const Size(140, 50)),
      onPressed: action,
      icon: Icon(icon),
      label: Text(label),
    );
  }
}

/// Method-specific content for the shared timer, weight and chart layout.
class _MonitorReadings {
  const _MonitorReadings({
    required this.title,
    this.timeDetail,
    this.weightDetail,
    this.metric,
    this.stage,
    this.progress,
    this.target,
    this.targets = const [],
    this.firstDripMs,
    this.hasPlan = false,
  });

  final String title;
  final Widget? timeDetail;
  final Widget? weightDetail;
  final Widget? metric;
  final Widget? stage;
  final double? progress;
  final double? target;
  final List<WeightTarget> targets;
  final int? firstDripMs;
  final bool hasPlan;
}

Widget _ratioMetric(AppLocalizations s, double? ratio) => _Metric(
  label: s.ratio,
  value: ratio == null
      ? '—'
      : '1:${formatBrewRatioMultiplier(ratio, regionalLocale.toString())}',
);

class _Reading extends StatelessWidget {
  const _Reading({
    required this.label,
    required this.value,
    this.detail,
    this.indicator,
    this.progress,
  });
  final String label;
  final String value;
  final Widget? detail;
  final Widget? indicator;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: theme.textTheme.titleMedium),
          ),
          Flexible(
            child: LayoutBuilder(
              builder: (context, bounds) => SizedBox(
                height: math.min(126, bounds.maxWidth * .47),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    value,
                    style: AppTheme.figures(theme.textTheme.displayLarge)
                        .copyWith(fontSize: 110, height: 1.15),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 48,
            child: FittedBox(fit: BoxFit.scaleDown, child: detail),
          ),
          SizedBox(
            height: 5,
            child: progress == null
                ? indicator
                : FractionallySizedBox(
                    widthFactor: .82,
                    child: LinearProgressIndicator(
                      value: progress,
                      borderRadius: BorderRadius.circular(4),
                      stopIndicatorRadius: 0,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.color,
    this.peak = false,
  });
  final String label;
  final String value;
  final Color? color;
  final bool peak;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 6),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        children: [
          Text(label),
          const SizedBox(width: 8),
          Text(
            peak ? AppLocalizations.of(context).curvePeak(value) : value,
            style: AppTheme.figures(Theme.of(context).textTheme.headlineSmall)
                .copyWith(color: color),
          ),
        ],
      ),
    ),
  );
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals, mapEquals, setEquals;
import 'package:flutter/material.dart';
import 'package:holybeans/domain/axis_ticks.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/curve_legend_button.dart';
import 'package:holybeans/ui/brews/curve_reveal.dart';
import 'package:holybeans/ui/brews/curve_view_model.dart';
import 'package:holybeans/ui/brews/extraction_readout.dart';
import 'package:holybeans/ui/brews/weight_targets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:intl/intl.dart' hide TextDirection;

part 'extraction_chart_painter.dart';

final emptyWeightCurve = ShotCurve(
  timesMs: const [0],
  flow: const [0],
  weight: const [0],
);

/// Weight in ink, flow in the accent, pressure in blue: told apart by
/// lightness as well as hue.
Color curveSeriesColor(BuildContext context, CurveSeries series) {
  final colors = Theme.of(context).colorScheme;
  final dark = Theme.of(context).brightness == Brightness.dark;
  return switch (series) {
    CurveSeries.weight => colors.onSurface,
    CurveSeries.flow => colors.primary,
    CurveSeries.pressure =>
      dark ? const Color(0xFF8FB8D8) : const Color(0xFF2F5F80),
  };
}

String curveSeriesLabel(AppLocalizations s, CurveSeries series) =>
    switch (series) {
      CurveSeries.weight => s.curveWeight,
      CurveSeries.flow => s.curveFlow,
      CurveSeries.pressure => s.curvePressure,
    };

/// Hold the live time axis steady between extensions. Once stopped the plot
/// fits the whole recording, regardless of the brewing method.
enum MonitorWindow {
  espresso(30000, 15000),
  filter(180000, 60000);

  const MonitorWindow(this.initialMs, this.stepMs);
  final int initialMs;
  final int stepMs;

  int spanMs(int elapsedMs) =>
      math.max(initialMs, (elapsedMs / stepMs).ceil() * stepMs);
}

/// A brew's recorded pressure and weight, with lightly filtered flow; a
/// scale's curve has no pressure. Pressure and flow share the left axis
/// (bar · ml/s), the weight has its own on the right, and time runs along
/// the bottom. Touching or dragging reads the values at that moment, the
/// chips show or hide series and the play button replays the brew from the
/// cursor and pauses it. [compact] draws only the lines, for small
/// previews.
class ExtractionChart extends StatefulWidget {
  const ExtractionChart({
    super.key,
    required this.curve,
    this.compact = false,
    this.interactive = true,
    this.height,
    this.flowUnit = 'ml/s',
    this.live = false,
    this.action,
    this.onExpand,
    this.monitorWindow,
    this.monitorLayout,
    this.replayable = true,
    this.revealOnOpen = false,
    this.showReadout = true,
    this.firstDripMs,
    this.showFlowStatistics = true,
    this.targetWeightGrams,
    this.weightTargets = const [],
  });

  final bool showFlowStatistics;
  final double? targetWeightGrams;
  final List<WeightTarget> weightTargets;

  final ShotCurve curve;
  final bool compact;
  final bool interactive;
  final double? height;

  /// Whether the curve is still being recorded: it grows as readings come
  /// and there is nothing to replay yet.
  final bool live;

  /// A button beside the line legend, such as the brew timer's start/stop.
  final Widget? action;
  final VoidCallback? onExpand;

  /// Landscape plot with fixed-height controls and a live time window.
  /// Inspecting a finished shot temporarily replaces the legend with values.
  final MonitorWindow? monitorWindow;
  bool get monitor => monitorWindow != null;

  /// Lets the monitor put the legend or sample in its header while the plot
  /// fills the space between the readings. Both share this chart's state.
  final Widget Function(Widget controls, Widget plot)? monitorLayout;

  /// Whether the readout offers replaying the shot; the brew form, which
  /// has its own timer button there, leaves it out to avoid two players.
  final bool replayable;

  /// Trace saved lines once in brew details, independently of replay.
  final bool revealOnOpen;

  /// The live filter form has its own progress below the plot.
  final bool showReadout;

  /// A machine measures flow in ml/s, a scale in g/s.
  final String flowUnit;

  /// Recorded first drip, otherwise statistics estimate it from cup weight.
  final int? firstDripMs;

  @override
  State<ExtractionChart> createState() => _ExtractionChartState();
}

class _ExtractionChartState extends State<ExtractionChart>
    with SingleTickerProviderStateMixin {
  late final visible = {...widget.curve.series};

  final model = CurveViewModel();
  bool _interacted = false;

  @override
  void initState() {
    super.initState();
    model.update(
      widget.curve,
      firstDripMs: widget.firstDripMs,
      live: widget.live,
    );
    model.addListener(_prepared);
  }

  void _prepared() => setState(() {});

  @override
  void didUpdateWidget(ExtractionChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.monitor && (widget.live || widget.curve.durationMs == 0)) {
      cursorMs = null;
    }
    if (oldWidget.curve != widget.curve) {
      final added = widget.curve.series.toSet().difference(
        oldWidget.curve.series.toSet(),
      );
      visible.addAll(added);
      visible.removeWhere((s) => !widget.curve.series.contains(s));
    }
    if (oldWidget.curve != widget.curve ||
        oldWidget.firstDripMs != widget.firstDripMs ||
        oldWidget.live != widget.live) {
      model.update(
        widget.curve,
        firstDripMs: widget.firstDripMs,
        live: widget.live,
      );
    }
  }

  /// Time under the finger or the replay, in milliseconds; null shows the
  /// whole shot with its final values.
  int? cursorMs;
  late final AnimationController replay = AnimationController(vsync: this)
    ..addListener(() {
      setState(
        () => cursorMs = (replay.value * widget.curve.durationMs).round(),
      );
    })
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        setState(() => cursorMs = null);
      }
    });

  @override
  void dispose() {
    model.removeListener(_prepared);
    model.dispose();
    replay.dispose();
    super.dispose();
  }

  /// Plays from the cursor, or from the start when there is none, and
  /// pauses where it is when already playing.
  void _togglePlay() {
    _interacted = true;
    if (replay.isAnimating) {
      setState(replay.stop);
      return;
    }
    final duration = widget.curve.durationMs;
    final ms = cursorMs;
    final from = ms != null && ms < duration ? ms / duration : 0.0;
    // Twice real time: long enough to follow, short enough to wait for.
    replay
      ..duration = Duration(milliseconds: duration ~/ 2)
      ..forward(from: from);
  }

  void _seek(Offset position, Rect plot) {
    _interacted = true;
    if (replay.isAnimating) replay.stop();
    final fraction = ((position.dx - plot.left) / plot.width).clamp(0.0, 1.0);
    setState(() => cursorMs = (fraction * widget.curve.durationMs).round());
  }

  Widget _controls(BuildContext context) {
    final s = AppLocalizations.of(context);
    if (!widget.interactive) {
      return Wrap(
        spacing: 12,
        runSpacing: 4,
        children: [
          for (final series in widget.curve.series)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.horizontal_rule,
                  size: 16,
                  color: curveSeriesColor(context, series),
                ),
                const SizedBox(width: 4),
                Text(
                  curveSeriesLabel(s, series),
                  style: Theme.of(context).textTheme.labelSmall,
                ),
              ],
            ),
        ],
      );
    }
    final seriesControls = Wrap(
      spacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final series in widget.curve.series)
          CurveLegendButton(
            key: ValueKey('curve-series-${series.name}'),
            label: curveSeriesLabel(s, series),
            color: curveSeriesColor(context, series),
            selected: visible.contains(series),
            onPressed: () => setState(() {
              _interacted = true;
              visible.contains(series)
                  ? visible.remove(series)
                  : visible.add(series);
            }),
          ),
      ],
    );
    final action =
        widget.action ??
        (!widget.live && widget.replayable
            ? IconButton(
                key: const ValueKey('curve-replay'),
                tooltip: replay.isAnimating ? s.curvePause : s.curveReplay,
                onPressed: widget.curve.durationMs > 0 ? _togglePlay : null,
                icon: Icon(
                  replay.isAnimating
                      ? Icons.pause_rounded
                      : Icons.play_arrow_rounded,
                ),
              )
            : null);
    if (widget.monitor) {
      final ms = cursorMs;
      final curve = widget.curve;
      final number = NumberFormat('0.0', regionalLocale.toString());
      return SizedBox(
        height: 48,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: ms == null
              ? seriesControls
              : Text(
                  [
                    '${number.format(ms / 1000)} s',
                    for (final series in curve.series)
                      if (visible.contains(series))
                        '${number.format(curve.values(series)[curve.indexAt(ms)])} ${switch (series) {
                          CurveSeries.weight => 'g',
                          CurveSeries.flow => widget.flowUnit,
                          CurveSeries.pressure => 'bar',
                        }}',
                  ].join('   ·   '),
                  key: const ValueKey('monitor-sample'),
                ),
        ),
      );
    }
    if (widget.onExpand != null) {
      return Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          seriesControls,
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ?action,
              IconButton(
                key: const ValueKey('expand-extraction'),
                tooltip: s.expandExtraction,
                icon: const Icon(Icons.fullscreen_rounded),
                onPressed: widget.onExpand,
              ),
            ],
          ),
        ],
      );
    }
    if (action == null) return seriesControls;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: seriesControls),
        const SizedBox(width: 8),
        SizedBox(height: 48, child: action),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final layout = widget.monitorLayout;
    if (layout == null) {
      return _chart(context, widget.height ?? (widget.compact ? 72 : 220));
    }
    return layout(
      _controls(context),
      LayoutBuilder(
        builder: (context, bounds) => _chart(context, bounds.maxHeight),
      ),
    );
  }

  Widget _chart(BuildContext context, double height) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final prepared = model.value;
    if (prepared == null) {
      return SizedBox(
        height: height,
        child: Center(
          child: model.error == null
              ? const CircularProgressIndicator(
                  key: ValueKey('curve-preparing'),
                )
              : Text(s.curveProcessingFailed),
        ),
      );
    }
    final curve = prepared.recorded;
    final shown = prepared.shown;
    final number = NumberFormat('0.0', regionalLocale.toString());
    final drawn = widget.compact
        ? {...curve.series}
        : visible.intersection(curve.series.toSet());
    final targetsOnAxis = widget.monitor && widget.weightTargets.isNotEmpty;
    Widget paintChart(Animation<double>? reveal) => RepaintBoundary(
      child: CustomPaint(
        painter: _ChartPainter(
          liveWindow: widget.live ? widget.monitorWindow : null,
          targetsOnAxis: targetsOnAxis,
          firstDripMs: widget.monitor ? widget.firstDripMs : null,
          reveal: reveal,
          curve: shown,
          display: prepared.display,
          peaks: prepared.peaks,
          recorded: curve,
          visible: drawn,
          tickFormat: NumberFormat('0.#', regionalLocale.toString()),
          colors: {
            for (final series in CurveSeries.values)
              series: curveSeriesColor(context, series),
          },
          gridColor: theme.colorScheme.outlineVariant,
          labelStyle: theme.textTheme.labelSmall!.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          cursorMs: widget.compact ? null : cursorMs,
          compact: widget.compact,
          flowUnit: widget.flowUnit,
          targetWeightGrams: widget.targetWeightGrams,
          weightTargets: widget.weightTargets,
          targetAccent: theme.colorScheme.primary,
          background: widget.monitor
              ? theme.colorScheme.surfaceContainerLowest
              : theme.colorScheme.surface,
        ),
      ),
    );
    final chart = SizedBox(
      height: height,
      width: double.infinity,
      child:
          widget.revealOnOpen && !_interacted && !widget.live && !widget.compact
          ? CurveReveal(builder: paintChart)
          : paintChart(null),
    );
    final duration = number.format(curve.durationMs / 1000);
    // The peak: a filter brew's last weight drops when the brewer is lifted.
    final finalWeight = number.format(
      curve.weight.isEmpty ? 0 : curve.maxOf(CurveSeries.weight),
    );
    final summary = curve.series.contains(CurveSeries.pressure)
        ? s.curveSummary(
            duration,
            number.format(curve.maxOf(CurveSeries.pressure)),
            finalWeight,
          )
        : s.weightCurveSummary(duration, finalWeight);
    if (widget.compact) {
      return Semantics(label: summary, excludeSemantics: true, child: chart);
    }
    return Semantics(
      label:
          '${s.extractionCurve}. $summary${drawn.contains(CurveSeries.weight) && widget.weightTargets.isNotEmpty ? '. ${widget.weightTargets.map((t) => t.label).join(', ')}' : ''}',
      container: true,
      child: Column(
        key: const ValueKey('extraction-chart'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.monitorLayout == null) _controls(context),
          LayoutBuilder(
            builder: (context, constraints) {
              if (!widget.interactive ||
                  (widget.monitor
                      ? widget.live || curve.durationMs == 0
                      : !widget.showReadout)) {
                return ExcludeSemantics(child: chart);
              }
              void clearCursor() => setState(() => cursorMs = null);
              final plot = _ChartPainter.plotRect(
                Size(constraints.maxWidth, height),
                visible: drawn,
                compact: false,
                targetsOnAxis: targetsOnAxis,
              );
              return GestureDetector(
                onTapDown: (details) => _seek(details.localPosition, plot),
                onHorizontalDragUpdate: (details) =>
                    _seek(details.localPosition, plot),
                onHorizontalDragEnd: (_) => clearCursor(),
                onHorizontalDragCancel: widget.monitor ? clearCursor : null,
                onTapUp: (_) {
                  if (widget.monitor) clearCursor();
                },
                onTapCancel: widget.monitor ? clearCursor : null,
                child: ExcludeSemantics(child: chart),
              );
            },
          ),
          if (widget.showReadout) ...[
            const SizedBox(height: 8),
            ExtractionReadout(
              curve: curve,
              visible: drawn,
              flowUnit: widget.flowUnit,
              cursorMs: cursorMs,
              flowStats: prepared.flowStats,
              peaks: prepared.peaks,
              showFlowStatistics: widget.showFlowStatistics,
              showTotals: widget.live,
            ),
          ],
        ],
      ),
    );
  }
}

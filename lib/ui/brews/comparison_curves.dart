import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:holybeans/domain/brew_comparison.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/comparison_playback.dart';
import 'package:holybeans/ui/brews/comparison_plot.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/core/regional_numbers.dart';

class ComparisonCurves extends StatefulWidget {
  const ComparisonCurves({super.key, required this.a, required this.b});
  final ComparisonCurve? a;
  final ComparisonCurve? b;

  @override
  State<ComparisonCurves> createState() => _ComparisonCurvesState();
}

class _ComparisonCurvesState extends State<ComparisonCurves>
    with SingleTickerProviderStateMixin, ComparisonPlayback {
  CurveSeries selected = CurveSeries.weight;
  bool showA = true;
  bool showB = true;
  final cursor = ValueNotifier(0.0);

  @override
  double get playbackPosition => cursor.value;

  @override
  void updatePlaybackPosition(double value) => cursor.value = value;

  @override
  void didUpdateWidget(ComparisonCurves oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.a != oldWidget.a || widget.b != oldWidget.b) {
      pausePlayback();
      cursor.value = 0;
    }
  }

  @override
  void dispose() {
    cursor.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final curves = [widget.a, widget.b];
    final available = CurveSeries.values
        .where(
          (series) =>
              curves.any((curve) => curve?.samples(series).isNotEmpty ?? false),
        )
        .toList();
    if (available.isEmpty) return Text(s.comparisonCurvesMissing);
    final series = available.contains(selected) ? selected : available.first;
    final hasA = widget.a?.samples(series).isNotEmpty ?? false;
    final hasB = widget.b?.samples(series).isNotEmpty ?? false;
    final a = showA && hasA ? widget.a : null;
    final b = showB && hasB ? widget.b : null;
    final split = a != null && b != null && !canOverlayCurves(a, b, series);
    final duration = math
        .max(
          1000,
          curves.whereType<ComparisonCurve>().fold<int>(
            0,
            (time, curve) => math.max(time, curve.curve.durationMs),
          ),
        )
        .toDouble();
    final number = RegionalNumberFormat('0.#');
    String at(ComparisonCurve? curve, double timeMs) {
      if (curve == null) return s.comparisonMissing;
      final samples = curve.samples(series);
      if (samples.isEmpty ||
          timeMs < samples.first.timeMs ||
          timeMs > samples.last.timeMs) {
        return s.comparisonMissing;
      }
      final closest = samples.reduce(
        (a, b) =>
            (a.timeMs - timeMs).abs() <= (b.timeMs - timeMs).abs() ? a : b,
      );
      return '${number.format(closest.value)} ${curve.unit(series)}';
    }

    final theme = Theme.of(context);
    final colorA = theme.colorScheme.primary;
    final colorB = theme.colorScheme.onSurface;
    Widget plot(ComparisonCurve? first, ComparisonCurve? second) => SizedBox(
      key: ValueKey(
        'comparison-plot-${first != null ? 'a' : 'b'}-${series.name}',
      ),
      height: 240,
      child: RepaintBoundary(
        child: ValueListenableBuilder(
          valueListenable: cursor,
          builder: (_, timeMs, _) => CustomPaint(
            painter: ComparisonPlotPainter.elapsed(
              a: first,
              b: second,
              series: series,
              durationMs: duration,
              cursorMs: timeMs,
              colorA: colorA,
              colorB: colorB,
              grid: theme.colorScheme.outlineVariant,
              textColor: theme.colorScheme.onSurfaceVariant,
              locale: regionalLocale.toString(),
            ),
          ),
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final item in available)
              ChoiceChip(
                key: ValueKey('comparison-series-${item.name}'),
                label: Text(switch (item) {
                  CurveSeries.weight => s.curveWeight,
                  CurveSeries.flow => s.curveFlow,
                  CurveSeries.pressure => s.curvePressure,
                }),
                selected: series == item,
                onSelected: (_) => setState(() => selected = item),
              ),
          ],
        ),
        Wrap(
          spacing: 12,
          children: [
            FilterChip(
              key: const ValueKey('comparison-curve-a'),
              avatar: Icon(Icons.show_chart, color: colorA),
              label: const Text('A ━'),
              selected: showA,
              onSelected: widget.a == null
                  ? null
                  : (value) => setState(() => showA = value),
            ),
            FilterChip(
              key: const ValueKey('comparison-curve-b'),
              avatar: Icon(Icons.show_chart, color: colorB),
              label: const Text('B ┄'),
              selected: showB,
              onSelected: widget.b == null
                  ? null
                  : (value) => setState(() => showB = value),
            ),
          ],
        ),
        if (widget.a == null) Text('A: ${s.comparisonCurvesMissing}'),
        if (widget.b == null) Text('B: ${s.comparisonCurvesMissing}'),
        if (widget.a != null && !hasA) Text('A: ${s.comparisonMissing}'),
        if (widget.b != null && !hasB) Text('B: ${s.comparisonMissing}'),
        Text(s.comparisonCurveTime, style: theme.textTheme.bodySmall),
        if (split) ...[
          const SizedBox(height: 8),
          Text(s.comparisonFlowUnits),
          Text('A (${a.unit(series)})'),
          plot(a, null),
          Text('B (${b.unit(series)})'),
          plot(null, b),
        ] else ...[
          Text(
            (a ?? b ?? curves.whereType<ComparisonCurve>().first).unit(series),
          ),
          plot(a, b),
        ],
        Row(
          children: [
            playbackButton(min: 0, max: duration),
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: cursor,
                builder: (_, timeMs, _) => Slider(
                  key: const ValueKey('comparison-curve-time'),
                  value: timeMs.clamp(0, duration),
                  max: duration,
                  label: formatDuration((timeMs / 1000).round()),
                  onChangeStart: (_) => pausePlayback(),
                  onChanged: (value) {
                    pausePlayback();
                    updatePlaybackPosition(value);
                  },
                ),
              ),
            ),
          ],
        ),
        ValueListenableBuilder(
          valueListenable: cursor,
          builder: (_, timeMs, _) => Text(
            '${formatDuration((timeMs / 1000).round())}    '
            'A: ${at(a, timeMs)}    B: ${at(b, timeMs)}',
          ),
        ),
      ],
    );
  }
}

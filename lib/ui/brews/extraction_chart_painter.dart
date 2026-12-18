part of 'extraction_chart.dart';

class _ChartPainter extends CustomPainter {
  _ChartPainter({
    required this.liveWindow,
    required this.targetsOnAxis,
    required this.firstDripMs,
    required this.reveal,
    required this.curve,
    required this.display,
    required this.peaks,
    required this.recorded,
    required this.visible,
    required this.tickFormat,
    required this.colors,
    required this.gridColor,
    required this.labelStyle,
    required this.cursorMs,
    required this.compact,
    required this.flowUnit,
    required this.targetWeightGrams,
    required this.weightTargets,
    required this.targetAccent,
    required this.background,
  }) : _targetValues = [
         for (final target in weightTargets)
           (target.grams, target.label, target.active),
       ],
       super(repaint: reveal);

  final Animation<double>? reveal;
  final MonitorWindow? liveWindow;
  final bool targetsOnAxis;
  final int? firstDripMs;

  int get _spanMs => liveWindow?.spanMs(curve.durationMs) ?? curve.durationMs;

  final double? targetWeightGrams;
  final List<WeightTarget> weightTargets;
  final List<(double, String, bool)> _targetValues;

  final ShotCurve curve;
  final ShotCurve recorded;
  final ShotCurve display;
  final Map<CurveSeries, double> peaks;
  final Set<CurveSeries> visible;
  final NumberFormat tickFormat;
  final Map<CurveSeries, Color> colors;
  final Color gridColor;
  final TextStyle labelStyle;
  final int? cursorMs;
  final bool compact;
  final String flowUnit;
  final Color targetAccent;
  final Color background;

  static bool _isLiquid(CurveSeries series) => series != CurveSeries.weight;

  /// Where the lines go inside [size], leaving room for the axes in use.
  static Rect plotRect(
    Size size, {
    required Set<CurveSeries> visible,
    required bool compact,
    required bool targetsOnAxis,
  }) {
    if (compact) return Rect.fromLTRB(2, 2, size.width - 2, size.height - 2);
    final left = visible.any(_isLiquid) ? 32.0 : 8.0;
    final right = !visible.contains(CurveSeries.weight)
        ? 8.0
        : targetsOnAxis
        ? 46.0
        : 32.0;
    return Rect.fromLTRB(left, 18, size.width - right, size.height - 20);
  }

  /// Top of the left axis (pressure and flow) or of the right one (weight).
  double _top(bool liquid) {
    final max = [
      if (!liquid && visible.contains(CurveSeries.weight))
        targetWeightGrams ?? 0,
      if (!liquid && visible.contains(CurveSeries.weight))
        for (final target in weightTargets)
          if (target.grams.isFinite && target.grams > 0) target.grams,
      for (final series in CurveSeries.values)
        if (visible.contains(series) && _isLiquid(series) == liquid)
          // A knock on the scale would squash the brew under its spike;
          // pressure keeps its real peak, which is labelled.
          peaks[series] ?? 0,
    ].fold(0.0, math.max);
    final ticks = axisTicks(max);
    return ticks.isEmpty ? 1 : ticks.last;
  }

  TextPainter _label(String text, Color color) => TextPainter(
    text: TextSpan(
      text: text,
      style: labelStyle.copyWith(color: color),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  void _paintLabel(Canvas canvas, String text, Color color, Offset at) {
    final label = _label(text, color);
    label.paint(canvas, at);
    label.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (curve.timesMs.length < 2 || curve.durationMs <= 0) {
      // Nothing recorded yet: an empty plot, waiting for the first samples.
      if (!compact) _paintEmpty(canvas, size);
      return;
    }
    final plot = plotRect(
      size,
      visible: visible,
      compact: compact,
      targetsOnAxis: targetsOnAxis,
    );
    final spanMs = _spanMs;
    double x(int ms) => plot.left + plot.width * ms / spanMs;
    final liquidTop = _top(true);
    final weightTop = _top(false);
    double y(CurveSeries series, double value) =>
        plot.bottom -
        plot.height *
            (value / (_isLiquid(series) ? liquidTop : weightTop)).clamp(
              0.0,
              1.0,
            );

    // Interpolate the actual painted segment, including axis clipping and
    // display downsampling. Readouts keep their original recorded values.
    Offset pointOnLine(CurveSeries series, int ms) {
      final times = display.timesMs;
      final values = display.values(series);
      final nearest = display.indexAt(ms);
      Offset point(int i) => Offset(x(times[i]), y(series, values[i]));
      if (ms <= times.first) return point(0);
      if (ms >= times.last) return point(times.length - 1);
      if (times[nearest] == ms) return point(nearest);
      final left = times[nearest] < ms ? nearest : nearest - 1;
      final right = left + 1;
      final fraction = (ms - times[left]) / (times[right] - times[left]);
      return Offset.lerp(point(left), point(right), fraction)!;
    }

    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    final faint = Paint()
      ..color = gridColor.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    if (!compact) _paintAxes(canvas, plot, x, liquidTop, weightTop, faint);
    canvas.drawLine(plot.bottomLeft, plot.bottomRight, grid);

    if (firstDripMs case final drip?
        when drip > 0 && drip <= curve.durationMs) {
      final tip = Offset(x(drip), plot.bottom - 18);
      canvas.drawPath(
        Path()
          ..moveTo(tip.dx, tip.dy)
          ..relativeCubicTo(-14, 18, 14, 18, 0, 0),
        Paint()..color = labelStyle.color!,
      );
    }

    if (targetWeightGrams case final target?
        when target > 0 && visible.contains(CurveSeries.weight)) {
      final dy = y(CurveSeries.weight, target);
      final paint = Paint()
        ..color = colors[CurveSeries.weight]!.withValues(alpha: 0.55)
        ..strokeWidth = 1.5;
      for (var dx = plot.left; dx < plot.right; dx += 10) {
        canvas.drawLine(
          Offset(dx, dy),
          Offset(math.min(dx + 6, plot.right), dy),
          paint,
        );
      }
      final label = _label(
        '${tickFormat.format(target)} g',
        colors[CurveSeries.weight]!,
      );
      label.paint(
        canvas,
        Offset(plot.left + 4, math.max(plot.top, dy - label.height - 3)),
      );
      label.dispose();
    }
    if (!compact && visible.contains(CurveSeries.weight)) {
      paintWeightTargets(
        canvas,
        plot,
        weightTargets,
        (grams) => y(CurveSeries.weight, grams),
        labelStyle,
        colors[CurveSeries.weight]!,
        targetAccent,
        background,
        drawLabels: false,
      );
    }
    final progress = Curves.easeOut.transform(reveal?.value ?? 1);
    final endMs = (curve.durationMs * progress).round();
    for (final series in CurveSeries.values) {
      if (!visible.contains(series)) continue;
      final values = display.values(series);
      final path = Path()
        ..moveTo(x(display.timesMs.first), y(series, values.first));
      for (var i = 1; i < values.length; i++) {
        if (display.timesMs[i] > endMs) {
          final end = pointOnLine(series, endMs);
          path.lineTo(end.dx, end.dy);
          break;
        }
        path.lineTo(x(display.timesMs[i]), y(series, values[i]));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = colors[series]!
          ..style = PaintingStyle.stroke
          ..strokeWidth = compact ? 1.5 : 2.2
          ..strokeJoin = StrokeJoin.round
          ..strokeCap = StrokeCap.round,
      );
      if (liveWindow != null) {
        canvas.drawCircle(
          pointOnLine(series, endMs),
          3.5,
          Paint()..color = colors[series]!,
        );
      }
    }

    if (!compact &&
        visible.contains(CurveSeries.pressure) &&
        recorded.pressure.isNotEmpty) {
      final peak = recorded.maxOf(CurveSeries.pressure);
      final index = recorded.pressure.indexOf(peak);
      if (recorded.timesMs[index] <= endMs) {
        final point = pointOnLine(
          CurveSeries.pressure,
          recorded.timesMs[index],
        );
        final color = colors[CurveSeries.pressure]!;
        canvas.drawCircle(point, 3.5, Paint()..color = color);
        final label = _label('${tickFormat.format(peak)} bar', color);
        label.paint(
          canvas,
          Offset(
            (point.dx + 7).clamp(
              plot.left,
              math.max(plot.left, plot.right - label.width),
            ),
            (point.dy - label.height - 4).clamp(
              plot.top + 2,
              plot.bottom - label.height,
            ),
          ),
        );
        label.dispose();
      }
    }

    if (cursorMs case final ms?) {
      final cx = x(ms.clamp(0, curve.durationMs));
      canvas.drawLine(
        Offset(cx, plot.top),
        Offset(cx, plot.bottom),
        Paint()
          ..color = labelStyle.color!
          ..strokeWidth = 1.2,
      );
      for (final series in CurveSeries.values) {
        if (!visible.contains(series)) continue;
        canvas.drawCircle(
          pointOnLine(series, ms),
          4,
          Paint()..color = colors[series]!,
        );
      }
    }
    if (!compact && !targetsOnAxis && visible.contains(CurveSeries.weight)) {
      paintWeightTargets(
        canvas,
        plot,
        weightTargets,
        (grams) => y(CurveSeries.weight, grams),
        labelStyle,
        colors[CurveSeries.weight]!,
        targetAccent,
        background,
        drawLines: false,
      );
    }
  }

  /// The baseline, a few faint gridlines and the units of the axes in use.
  void _paintEmpty(Canvas canvas, Size size) {
    final plot = plotRect(
      size,
      visible: visible,
      compact: false,
      targetsOnAxis: targetsOnAxis,
    );
    final faint = Paint()
      ..color = gridColor.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    for (var line = 1; line <= 4; line++) {
      final dy = plot.bottom - plot.height * line / 4;
      canvas.drawLine(Offset(plot.left, dy), Offset(plot.right, dy), faint);
    }
    canvas.drawLine(
      plot.bottomLeft,
      plot.bottomRight,
      Paint()
        ..color = gridColor
        ..strokeWidth = 1,
    );
    if (visible.any(_isLiquid)) {
      _paintLabel(
        canvas,
        flowUnit,
        labelStyle.color!,
        Offset(plot.left - 28, 0),
      );
    }
    if (visible.contains(CurveSeries.weight)) {
      _paintLabel(
        canvas,
        'g',
        colors[CurveSeries.weight]!,
        Offset(plot.right + 5, 0),
      );
      final top = _top(false);
      if (targetsOnAxis) _paintTargetAxis(canvas, plot, top);
      paintWeightTargets(
        canvas,
        plot,
        weightTargets,
        (grams) => plot.bottom - plot.height * (grams / top).clamp(0.0, 1.0),
        labelStyle,
        colors[CurveSeries.weight]!,
        targetAccent,
        background,
        drawLabels: !targetsOnAxis,
      );
    }
  }

  // In the monitor the planned weights replace the regular gram ticks.
  // Leave each value at its true level. On dense plans keep the active
  // target first, then as many other labels as fit, retaining every line.
  void _paintTargetAxis(Canvas canvas, Rect plot, double top) {
    final occupied = <Rect>[];
    final format = NumberFormat('0.##', tickFormat.locale);
    void tick(double grams, {bool active = false}) {
      if (!grams.isFinite || grams < 0 || grams > top) return;
      final label = _label(
        format.format(grams),
        active ? targetAccent : colors[CurveSeries.weight]!,
      );
      final dy = plot.bottom - plot.height * grams / top;
      final at = Offset(plot.right + 5, dy - label.height / 2);
      final bounds = (at & label.size).inflate(1);
      if (!occupied.any(bounds.overlaps)) {
        occupied.add(bounds);
        label.paint(canvas, at);
      }
      label.dispose();
    }

    for (final target in weightTargets.where((t) => t.active)) {
      tick(target.grams, active: true);
    }
    for (final target in weightTargets.where((t) => !t.active)) {
      tick(target.grams);
    }
    tick(0);
    tick(top);
  }

  /// Gridlines, tick labels and units: bar · ml/s on the left, grams on the
  /// right in the weight's colour, seconds along the bottom.
  void _paintAxes(
    Canvas canvas,
    Rect plot,
    double Function(int ms) x,
    double liquidTop,
    double weightTop,
    Paint faint,
  ) {
    final neutral = labelStyle.color!;
    final weightColor = colors[CurveSeries.weight]!;
    final liquid = visible.any(_isLiquid);
    final weight = visible.contains(CurveSeries.weight);
    double level(double value, double top) =>
        plot.bottom - plot.height * value / top;

    if (liquid) {
      for (final tick in axisTicks(liquidTop)) {
        final dy = level(tick, liquidTop);
        canvas.drawLine(Offset(plot.left, dy), Offset(plot.right, dy), faint);
        final label = _label(tickFormat.format(tick), neutral);
        label.paint(
          canvas,
          Offset(plot.left - 5 - label.width, dy - label.height / 2),
        );
        label.dispose();
      }
      final unit = [
        if (visible.contains(CurveSeries.pressure)) 'bar',
        if (visible.contains(CurveSeries.flow)) flowUnit,
      ].join(', ');
      _paintLabel(canvas, unit, neutral, Offset(plot.left - 28, 0));
    }
    if (weight) {
      if (targetsOnAxis) {
        _paintTargetAxis(canvas, plot, weightTop);
      } else {
        for (final tick in axisTicks(weightTop)) {
          final dy = level(tick, weightTop);
          if (!liquid) {
            canvas.drawLine(
              Offset(plot.left, dy),
              Offset(plot.right, dy),
              faint,
            );
          }
          _paintLabel(
            canvas,
            tickFormat.format(tick),
            weightColor,
            Offset(plot.right + 5, dy - 7),
          );
        }
      }
      final unit = _label('g', weightColor);
      unit.paint(canvas, Offset(plot.right + 5, 0));
      unit.dispose();
    }

    final seconds = _spanMs / 1000;
    for (final tick
        in liveWindow != null ? timeTicks(seconds) : axisTicks(seconds)) {
      if (tick > seconds) break;
      final ms = (tick * 1000).round();
      canvas.drawLine(
        Offset(x(ms), plot.top),
        Offset(x(ms), plot.bottom),
        faint,
      );
      final label = _label(formatDuration(ms ~/ 1000), neutral);
      final dx = (x(ms) - label.width / 2).clamp(
        plot.left - label.width / 2,
        plot.right - label.width,
      );
      label.paint(canvas, Offset(dx, plot.bottom + 4));
      label.dispose();
    }
  }

  @override
  bool shouldRepaint(_ChartPainter old) =>
      old.liveWindow != liveWindow ||
      old.targetsOnAxis != targetsOnAxis ||
      old.firstDripMs != firstDripMs ||
      old.reveal != reveal ||
      old.targetWeightGrams != targetWeightGrams ||
      !listEquals(old._targetValues, _targetValues) ||
      old.targetAccent != targetAccent ||
      old.background != background ||
      old.curve != curve ||
      old.recorded != recorded ||
      old.display != display ||
      !mapEquals(old.peaks, peaks) ||
      !mapEquals(old.colors, colors) ||
      old.labelStyle != labelStyle ||
      old.tickFormat.locale != tickFormat.locale ||
      old.compact != compact ||
      old.flowUnit != flowUnit ||
      old.cursorMs != cursorMs ||
      old.gridColor != gridColor ||
      !setEquals(old.visible, visible);
}

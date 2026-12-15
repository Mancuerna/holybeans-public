import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

const _timeAxisInsets = EdgeInsets.only(left: 36, right: 6);

Color _bandColor(Color color) => color.withValues(alpha: .20);

class CaffeineChart extends StatefulWidget {
  const CaffeineChart(this.timeline, {super.key});
  final CaffeineTimeline timeline;

  @override
  State<CaffeineChart> createState() => _CaffeineChartState();
}

class _CaffeineChartState extends State<CaffeineChart> {
  DateTime? selection;
  bool _pointerDown = false;
  bool _stepping = false;
  late int _axisStep = _stepFor(widget.timeline);

  static int _stepFor(CaffeineTimeline t) {
    final high = [
      t.estimatesAt(t.start).high,
      t.estimatesAt(t.now, simulated: true).high,
      for (final peak in t.peaks) t.estimatesAt(peak).high,
    ].reduce(math.max);
    return math.max(10, (high / 40).ceil() * 10);
  }

  @override
  void didUpdateWidget(CaffeineChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    final model = widget.timeline;
    if (model != oldWidget.timeline) _axisStep = _stepFor(model);
    if (model.extraMg != oldWidget.timeline.extraMg ||
        model.bedtime != oldWidget.timeline.bedtime ||
        !DateUtils.isSameDay(model.now, oldWidget.timeline.now)) {
      selection = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.timeline;
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final time = selection ?? t.now;
    final comparing = t.extraMg > 0 && !time.isBefore(t.now);
    String? bandLabel(DateTime at) {
      final simulated = t.extraMg > 0 && !at.isBefore(t.now);
      final amount = t.estimatesAt(at, simulated: simulated);
      if (amount.high == 0) return null;
      String endpoint(double mg) => mg < .5 ? '<1' : mg.round().toString();
      final low = endpoint(amount.low);
      final high = endpoint(amount.high);
      return [
        if (simulated) s.caffeineScenario,
        s.caffeineHalfLifeBand,
        if (low != high) '$low–$high mg' else caffeineMg(amount.mg),
      ].join(' · ');
    }

    String label(DateTime at) => at == t.now
        ? s.caffeineNow
        : DateUtils.isSameDay(at, t.now)
        ? formatRegionalTime(at, regionalLocale)
        : formatRegionalDateTime(at, regionalLocale);
    void select(DateTime at) {
      final next = at == t.now ? null : at;
      if (next != selection) setState(() => selection = next);
    }

    final min = t.start.difference(t.now).inMinutes.toDouble();
    final max = t.end.difference(t.now).inMinutes.toDouble();
    final value = time.difference(t.now).inMinutes.toDouble().clamp(min, max);
    const step = 5.0;
    DateTime fromSlider(double minutes) =>
        t.now.add(Duration(minutes: minutes.clamp(min, max).round()));
    // Continuous sliders use a percentage of the range for keyboard and
    // screen-reader actions. Keep these at five minutes in both directions.
    DateTime adjusted(double v) {
      final direction = (v - value).round().sign;
      return direction == 0 ? time : fromSlider(value + direction * step);
    }

    DateTime scrubbed(double v) =>
        fromSlider(v == min || v == max ? v : (v / step).round() * step);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(s.caffeineCurve, style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              children: [
                Text(label(time), style: theme.textTheme.bodyMedium),
                Text(
                  remainingMg(t, time),
                  style: AppTheme.figures(theme.textTheme.titleLarge)
                      .copyWith(color: colors.primary),
                ),
                if (comparing)
                  Text(
                    '→ ${caffeineMg(t.at(time, simulated: true))}',
                    style: AppTheme.figures(theme.textTheme.titleLarge)
                        .copyWith(color: colors.tertiary),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 194,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final painter = _CurvePainter(
                    t,
                    _axisStep,
                    regionalLocale,
                    MediaQuery.alwaysUse24HourFormatOf(context),
                    colors,
                    s.caffeineNow,
                    s.caffeineBed,
                    theme.textTheme.labelSmall!.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  );
                  void scrub(Offset position) =>
                      select(painter.timeAt(position.dx, constraints.biggest));
                  return GestureDetector(
                    key: const ValueKey('caffeine-curve'),
                    behavior: HitTestBehavior.opaque,
                    excludeFromSemantics: true,
                    onTapUp: (event) => scrub(event.localPosition),
                    onHorizontalDragUpdate: (event) =>
                        scrub(event.localPosition),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        RepaintBoundary(child: CustomPaint(painter: painter)),
                        CustomPaint(painter: _CursorPainter(painter, time)),
                      ],
                    ),
                  );
                },
              ),
            ),
            SizedBox(
              height: kMinInteractiveDimension,
              child: Listener(
                onPointerDown: (_) => _pointerDown = true,
                onPointerCancel: (_) => _pointerDown = false,
                // A quick tap can be recognized while dispatching pointer-up.
                onPointerUp: (_) =>
                    scheduleMicrotask(() => _pointerDown = false),
                child: Slider(
                  key: const ValueKey('caffeine-projection'),
                  padding: _timeAxisInsets,
                  min: min,
                  max: max,
                  value: value,
                  semanticFormatterCallback: (v) {
                    final at = adjusted(v);
                    return [
                      label(at),
                      remainingMg(t, at),
                      if (t.extraMg > 0 && !at.isBefore(t.now))
                        '${s.caffeineScenario} ${caffeineMg(t.at(at, simulated: true))}',
                      ?bandLabel(at),
                    ].join(' · ');
                  },
                  // Flutter animates the thumb between divisions. Snap the time
                  // ourselves so the thumb and cursor move in the same frame.
                  onChangeStart: (_) => _stepping = !_pointerDown,
                  onChangeEnd: (_) => _stepping = false,
                  onChanged: (v) =>
                      select(_stepping ? adjusted(v) : scrubbed(v)),
                ),
              ),
            ),
            if (bandLabel(time) case final band?)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Container(
                      width: 18,
                      height: 12,
                      decoration: BoxDecoration(
                        color: _bandColor(
                          comparing ? colors.tertiary : colors.primary,
                        ),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(band, style: theme.textTheme.bodySmall),
                    ),
                  ],
                ),
              ),
            if (selection != null)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () => select(t.now),
                  icon: const Icon(Icons.schedule),
                  label: Text(s.caffeineNow),
                ),
              )
            else
              Text(s.caffeineTimeHint, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(
    this.t,
    this.step,
    this.locale,
    this.use24HourFormat,
    this.colors,
    this.nowLabel,
    this.bedLabel,
    this.style,
  );
  final CaffeineTimeline t;
  final int step;
  final Locale locale;
  final bool use24HourFormat;
  final ColorScheme colors;
  final String nowLabel;
  final String bedLabel;
  final TextStyle style;

  Rect _plot(Size size) => Rect.fromLTRB(
    _timeAxisInsets.left,
    31,
    size.width - _timeAxisInsets.right,
    size.height - 24,
  );
  double get _span => t.end.difference(t.start).inMilliseconds.toDouble();

  DateTime timeAt(double x, Size size) {
    final plot = _plot(size);
    final fraction = ((x - plot.left) / plot.width).clamp(0.0, 1.0);
    final target = t.start.add(
      Duration(milliseconds: (fraction * _span).round()),
    );
    // A small magnetic target makes narrow peaks selectable on phones.
    var closest = target;
    var distance = 7.0;
    for (final at in [t.now, t.bedtime, ...t.peaks]) {
      final dx =
          target.difference(at).inMilliseconds.abs() / _span * plot.width;
      if (dx < distance) {
        closest = at;
        distance = dx;
      }
    }
    return closest;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final plot = _plot(size);
    double x(DateTime at) =>
        plot.left + at.difference(t.start).inMilliseconds / _span * plot.width;
    double y(double mg) => plot.bottom - plot.height * mg / (4 * step);
    void text(
      String label,
      double center,
      double top, {
      Color? color,
      bool right = false,
    }) {
      final p = TextPainter(
        text: TextSpan(
          text: label,
          style: style.copyWith(color: color),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final left = center - (right ? p.width : p.width / 2);
      p.paint(
        canvas,
        Offset(left.clamp(0.0, math.max(0.0, size.width - p.width)), top),
      );
      p.dispose();
    }

    final rule = Paint()
      ..color = colors.outlineVariant
      ..strokeWidth = 0.8;
    for (var i = 0; i <= 4; i++) {
      final mg = i * step;
      final height = y(mg.toDouble());
      canvas.drawLine(
        Offset(plot.left, height),
        Offset(plot.right, height),
        rule,
      );
      text('$mg', plot.left - 6, height - 7, right: true);
    }
    text('mg', plot.left - 6, 4, right: true);
    final hours = t.end.difference(t.start).inMinutes / 60;
    final tick = (hours / math.max(2, plot.width ~/ 70)).ceil();
    final first = DateTime(
      t.start.year,
      t.start.month,
      t.start.day,
      t.start.hour,
    );
    for (var hour = 0; hour <= hours + 1; hour += tick) {
      final at = first.add(Duration(hours: hour));
      if (at.isBefore(t.start) || at.isAfter(t.end)) continue;
      text(formatRegionalTime(at, locale), x(at), plot.bottom + 5);
    }
    Paint stroke(Color color) => Paint()
      ..style = PaintingStyle.stroke
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.4;
    void dash(Path path, Paint paint, {double length = 4}) {
      for (final metric in path.computeMetrics()) {
        for (var i = 0.0; i < metric.length; i += length + 5) {
          canvas.drawPath(metric.extractPath(i, i + length), paint);
        }
      }
    }

    Path curve(
      DateTime from,
      DateTime to, {
      bool simulation = false,
      Color? band,
    }) {
      final times = [
        for (
          var a = from.add(const Duration(minutes: 10));
          a.isBefore(to);
          a = a.add(const Duration(minutes: 10))
        )
          a,
        if (from.isBefore(t.now)) ...t.peaks,
        to,
      ]..sort();
      final line = <Offset>[];
      final upper = <Offset>[];
      final lower = <Offset>[];
      for (final at in {from, ...times}) {
        final amount = t.estimatesAt(at, simulated: simulation);
        final dx = x(at);
        void point(double subtract) {
          if (band != null) {
            upper.add(Offset(dx, y(amount.high - subtract)));
            lower.add(Offset(dx, y(amount.low - subtract)));
          }
          line.add(Offset(dx, y(amount.mg - subtract)));
        }

        if (from.isBefore(t.now) && t.doseAt(at) > 0 && at != from) {
          point(t.doseAt(at));
        }
        point(0);
      }
      if (band != null) {
        canvas.drawPath(
          Path()..addPolygon([...upper, ...lower.reversed], true),
          Paint()..color = _bandColor(band),
        );
      }
      return Path()..addPolygon(line, false);
    }

    final history = curve(t.start, t.now, band: colors.primary);
    final forecast = curve(
      t.now,
      t.end,
      band: t.extraMg > 0 ? null : colors.primary,
    );
    final simulated = t.extraMg > 0
        ? curve(t.now, t.end, simulation: true, band: colors.tertiary)
        : null;
    canvas.drawPath(history, stroke(colors.primary));
    dash(forecast, stroke(colors.primary));
    if (simulated != null) {
      canvas.drawLine(
        Offset(x(t.now), y(t.log.remaining)),
        Offset(x(t.now), y(t.log.remaining + t.extraMg)),
        stroke(colors.tertiary),
      );
      dash(simulated, stroke(colors.tertiary), length: 10);
    }
    final near = x(t.bedtime) - x(t.now) < 80;
    void marker(DateTime at, String label, Color color, double top) {
      text(label, x(at), top, color: color);
      dash(
        Path()
          ..moveTo(x(at), plot.top)
          ..lineTo(x(at), plot.bottom),
        stroke(color.withValues(alpha: .75))..strokeWidth = 1,
      );
    }

    marker(t.now, nowLabel, colors.primary, 0);
    marker(t.bedtime, bedLabel, colors.onSurface, near ? 14 : 0);
  }

  void paintCursor(Canvas canvas, Size size, DateTime cursor) {
    final plot = _plot(size);
    double x(DateTime at) =>
        plot.left + at.difference(t.start).inMilliseconds / _span * plot.width;
    double y(double mg) => plot.bottom - plot.height * mg / (4 * step);
    if (cursor != t.now && cursor != t.bedtime) {
      canvas.drawLine(
        Offset(x(cursor), plot.top),
        Offset(x(cursor), plot.bottom),
        Paint()..color = colors.onSurfaceVariant,
      );
    }
    void dot(DateTime at, {bool simulation = false}) {
      final center = Offset(x(at), y(t.at(at, simulated: simulation)));
      canvas.drawCircle(
        center,
        5,
        Paint()..color = colors.surfaceContainerLowest,
      );
      canvas.drawCircle(
        center,
        3.5,
        Paint()..color = simulation ? colors.tertiary : colors.primary,
      );
    }

    for (final at in {t.bedtime, t.now, cursor}) {
      dot(at);
      if (t.extraMg > 0 && !at.isBefore(t.now)) dot(at, simulation: true);
    }
  }

  @override
  bool shouldRepaint(_CurvePainter old) =>
      t != old.t ||
      locale != old.locale ||
      use24HourFormat != old.use24HourFormat ||
      colors != old.colors ||
      style != old.style ||
      nowLabel != old.nowLabel ||
      bedLabel != old.bedLabel;
}

class _CursorPainter extends CustomPainter {
  _CursorPainter(this.curve, this.cursor);
  final _CurvePainter curve;
  final DateTime cursor;

  @override
  void paint(Canvas canvas, Size size) =>
      curve.paintCursor(canvas, size, cursor);

  @override
  bool shouldRepaint(_CursorPainter old) =>
      cursor != old.cursor || curve.shouldRepaint(old.curve);
}

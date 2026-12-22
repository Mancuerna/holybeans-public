import 'package:flutter/material.dart';
import 'package:holybeans/domain/stock_forecast.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

/// Scrubbing repaints only this chart. The slider also exposes each day's
/// date and remaining weight to keyboard and screen-reader users.
class StockProjection extends StatefulWidget {
  const StockProjection({
    required this.today,
    required this.forecast,
    required this.end,
    super.key,
  });
  final DateTime today;
  final StockForecast forecast;
  final int end;

  @override
  State<StockProjection> createState() => _StockProjectionState();
}

class _StockProjectionState extends State<StockProjection> {
  int day = 0;

  void select(int next) {
    if (day != next) setState(() => day = next);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final region = regionalLocale;
    final forecast = widget.forecast;
    final end = widget.end;
    String date(int offset) => offset == 0
        ? s.today
        : formatRegionalDate(widget.today.add(Duration(days: offset)), region);
    String amount(int offset) =>
        formatGrams(forecast.remaining(offset), region.toString());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${s.forecastRemaining} · ${date(day)}'),
            Text(
              amount(day),
              key: const ValueKey('forecast-remaining'),
              style: AppTheme.figures(theme.textTheme.titleLarge)
                  .copyWith(color: theme.colorScheme.primary),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            // Share the plot's horizontal extent with the slider, even when
            // large text needs more room for the weight labels.
            final left = MediaQuery.textScalerOf(context)
                .scale(52)
                .clamp(0.0, constraints.maxWidth * 0.28);
            final insets = EdgeInsets.only(left: left, right: 12);
            final width = constraints.maxWidth - insets.horizontal;
            void scrub(Offset point) =>
                select((end * (point.dx / width).clamp(0, 1)).round());
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 128,
                  child: Row(
                    children: [
                      SizedBox(
                        width: left - 8,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            for (final grams in [
                              forecast.stock,
                              forecast.stock / 2,
                              0.0,
                            ])
                              FittedBox(
                                child: Text(
                                  formatGrams(grams, region.toString()),
                                  style: theme.textTheme.labelSmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: GestureDetector(
                          key: const ValueKey('forecast-curve'),
                          behavior: HitTestBehavior.opaque,
                          excludeFromSemantics: true,
                          onTapUp: (event) => scrub(event.localPosition),
                          onHorizontalDragUpdate: (event) =>
                              scrub(event.localPosition),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: CustomPaint(
                              size: Size.infinite,
                              painter: _ProjectionPainter(
                                theme.colorScheme,
                                day / end,
                                forecast.stock / forecast.daily / end,
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: insets.right),
                    ],
                  ),
                ),
                Padding(
                  padding: EdgeInsets.only(left: left - 12),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      Text(s.today, style: theme.textTheme.labelSmall),
                      Text(date(end), style: theme.textTheme.labelSmall),
                    ],
                  ),
                ),
                SizedBox(
                  height: kMinInteractiveDimension,
                  child: Slider(
                    padding: insets,
                    key: const ValueKey('forecast-slider'),
                    value: day.toDouble(),
                    max: end.toDouble(),
                    divisions: end,
                    semanticFormatterCallback: (v) =>
                        '${date(v.round())} · ${amount(v.round())}',
                    onChanged: (v) => select(v.round()),
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _ProjectionPainter extends CustomPainter {
  const _ProjectionPainter(this.colors, this.cursor, this.empty);
  final ColorScheme colors;
  final double cursor;
  final double empty;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint()..color = colors.outlineVariant;
    for (final y in [0.0, h / 2, h]) {
      canvas.drawLine(Offset(0, y), Offset(w, y), paint);
    }
    final zero = Offset(w * empty.clamp(0, 1), h);
    canvas.drawPath(
      Path()
        ..lineTo(zero.dx, h)
        ..lineTo(0, h)
        ..close(),
      paint..color = colors.primary.withValues(alpha: .10),
    );
    paint
      ..color = colors.primary
      ..strokeWidth = 2;
    canvas.drawLine(Offset.zero, zero, paint);
    canvas.drawLine(zero, Offset(w, h), paint);
    final x = w * cursor;
    canvas.drawLine(Offset(x, 0), Offset(x, h), paint..strokeWidth = 1);
    canvas.drawCircle(Offset(x, h * (cursor / empty).clamp(0, 1)), 4, paint);
  }

  @override
  bool shouldRepaint(_ProjectionPainter old) =>
      old.colors != colors || old.cursor != cursor || old.empty != empty;
}

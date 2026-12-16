import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bean_card_line.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

/// Reserve the same clock, archive and rating columns for the whole list.
/// Only the available width and text scale can move the roaster to a new row.
class BrewCardHeading extends StatelessWidget {
  const BrewCardHeading({
    super.key,
    required this.brew,
    required this.coffee,
    required this.process,
    required this.showDate,
    required this.showRating,
  });

  final Brew brew;
  final Coffee? coffee;
  final String process;
  final bool showDate;
  final bool showRating;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppLocalizations.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall!.copyWith(
      color: muted,
      fontSize: 13,
      height: 1.32,
      letterSpacing: 0,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final locale = regionalLocale;
    final time = DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs);
    final clockFormat = regionalTimeFormat(locale.toString());
    final timestamp = clockFormat.format(time);
    final rating = showRating ? brew.rating : null;
    final brand = Row(
      children: [
        if (brew.isFavorite) ...[
          Icon(
            Icons.favorite_rounded,
            key: ValueKey('brew-favorite-${brew.id}'),
            size: 17,
            color: theme.colorScheme.primary,
            semanticLabel: s.favoriteRecipe,
          ),
          const SizedBox(width: 5),
        ],
        Expanded(
          child: BeanCardLine(coffee?.roaster.trim() ?? '', style: small),
        ),
      ],
    );
    Widget fit(Widget child) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: child,
    );
    final clock = fit(
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.access_time, size: 15, color: muted),
          const SizedBox(width: 4),
          Text(
            timestamp,
            semanticsLabel: '${s.brewTime}: $timestamp',
            style: small.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
    final archive = brew.archivedAtMs == null
        ? null
        : Tooltip(
            message: s.archivedStatus,
            child: Icon(Icons.archive_outlined, size: 17, color: muted),
          );
    final score = rating == null
        ? null
        : fit(
            RatingBadge(
              rating: rating,
              localeName: locale.toString(),
              semanticLabel:
                  '${s.rating}: ${formatDecimal(rating, pattern: '0.#', locale: locale.toString())} / 10',
            ),
          );
    // Reserve room for AM/PM and a decimal score regardless of this row's values.
    final clockWidth =
        20 + scaler.scale(clockFormat.pattern?.contains('a') == true ? 64 : 40);
    final scoreWidth = 17 + scaler.scale(30);
    const menuInset = 26.0;
    const archiveWidth = 17.0;
    const gap = 7.0;
    final singleLineWidth =
        menuInset +
        archiveWidth +
        8 +
        gap * 2 +
        clockWidth +
        scoreWidth +
        scaler.scale(124);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final split = box.maxWidth < singleLineWidth;
            final row = Padding(
              padding: const EdgeInsetsDirectional.only(end: menuInset),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: 2 * scaler.scale(14)),
                child: Row(
                  children: [
                    if (split)
                      Expanded(child: clock)
                    else ...[
                      Expanded(child: brand),
                      const SizedBox(width: gap),
                      SizedBox(width: clockWidth, child: clock),
                    ],
                    const SizedBox(width: gap),
                    SizedBox(width: archiveWidth, child: archive),
                    const SizedBox(width: 8),
                    SizedBox(width: scoreWidth, child: score),
                  ],
                ),
              ),
            );
            if (!split) return row;
            return Column(children: [row, brand, const SizedBox(height: 2)]);
          },
        ),
        if (showDate) Text(formatRegionalDate(time, locale), style: small),
        const SizedBox(height: 1),
        BeanCardLine(
          coffee?.name ?? '—',
          style: theme.textTheme.titleMedium!.copyWith(
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
        if (process.isNotEmpty) ...[
          const SizedBox(height: 5),
          BeanCardLine(
            process,
            process: true,
            label: s.process,
            style: small.copyWith(fontSize: 13.5),
          ),
        ],
        if (brew.stockReviewPending == true)
          Text(s.stockReviewTitle, style: small),
      ],
    );
  }
}

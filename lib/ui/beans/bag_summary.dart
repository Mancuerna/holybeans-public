import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/photo_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:url_launcher/url_launcher.dart';

/// Stock, roast, rating and price tiles.
({List<StatItem> bag, List<StatItem> other}) coffeeDetailStats(
  AppLocalizations s,
  Coffee coffee,
  CoffeeStock stock, {
  required int brewCount,
}) {
  String grams(double value) => formatGrams(value, regionalLocale.toString());
  final initial = stock.initialGrams;
  final separatePurchases = stock.lots.any(
    (lot) => lot.separatePurchase == true,
  );
  final consumed = stock.consumedGrams;
  final pricePerKg = pricePerKgFor(
    paidPriceCents: coffee.paidPriceCents,
    initialGrams: initial,
  );
  final roastDates = [
    for (final lot in stock.lots) ?DateTime.tryParse(lot.roastDate ?? ''),
  ]..sort();
  final deviceLocale = regionalLocale;
  final level = coffee.roastLevel;
  String remainingWeight(double gramsLeft) => initial == null
      ? grams(gramsLeft)
      : "${formatDecimal(gramsLeft, pattern: '0.#', locale: regionalLocale.toString())} / ${grams(initial)}";
  return (
    bag: [
      if (stock.lots.isNotEmpty)
        StatItem(s.remaining, switch (stock.remainingGrams) {
          final remaining? => remainingWeight(remaining),
          null => s.unknownStock,
        }),
      if (stock.frozen.isNotEmpty)
        StatItem(s.frozen, grams(stock.frozenGrams), frozen: true),
      for (final roastDate in roastDates)
        StatItem(
          [
            beanDetailLabel(s.roastDate),
            if (level != null) roastLevelLabel(s, level),
          ].join(' · '),
          formatRegionalDate(roastDate, deviceLocale),
          caption: switch (daysSinceRoast(roastDate, DateTime.now())) {
            final days? => s.roastedDaysAgo(days),
            null => null,
          },
        ),
      if (roastDates.isEmpty && level != null)
        StatItem(s.roastLevel, roastLevelLabel(s, level)),
    ],
    other: [
      if (brewCount > 0)
        StatItem(
          s.consumed,
          consumed == null ? s.brewsCount(brewCount) : grams(consumed),
          caption: consumed == null ? null : s.brewsCount(brewCount),
        ),
      if (coffee.rating case final rating?)
        StatItem(
          s.rating,
          '${formatDecimal(rating, pattern: '0.#', locale: regionalLocale.toString())} / 10',
        ),
      if (coffee.paidPriceCents case final cents? when !separatePurchases)
        StatItem(
          beanDetailLabel(s.paidPrice),
          formatEuro(cents / 100, regionalLocale.toString()),
        ),
      if (pricePerKg != null && !separatePurchases)
        StatItem(
          s.pricePerKg,
          '${formatEuro(pricePerKg, regionalLocale.toString())}/kg',
        ),
    ],
  );
}

/// Groups the gallery with the stock and roast when there is room.
class BagSummary extends StatelessWidget {
  const BagSummary({
    super.key,
    required this.stream,
    required this.store,
    required this.coffee,
    required this.items,
  });
  final Stream<List<String>> stream;
  final PhotoStore? store;
  final Coffee coffee;
  final List<StatItem> items;

  @override
  Widget build(BuildContext context) => StreamBuilder<List<String>>(
    stream: stream,
    builder: (context, snapshot) => LayoutBuilder(
      builder: (context, box) {
        final s = AppLocalizations.of(context);
        final files = snapshot.data ?? const <String>[];
        final beside =
            files.isNotEmpty &&
            store != null &&
            items.isNotEmpty &&
            items.length <= 3 &&
            box.maxWidth >= MediaQuery.textScalerOf(context).scale(300);
        final facts = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            StatGrid(items: items, maxColumns: beside ? 1 : 3, grouped: true),
            if (coffee.isDecaf || coffee.shopUrl != null) ...[
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (coffee.isDecaf)
                    Chip(
                      key: const ValueKey('coffee-decaf-chip'),
                      avatar: const Icon(Icons.bedtime_outlined, size: 18),
                      label: Text(s.decaf),
                    ),
                  if (coffee.shopUrl case final url?)
                    TextButton.icon(
                      key: const ValueKey('coffee-shop-link'),
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => launchUrl(
                        Uri.parse(url),
                        mode: LaunchMode.externalApplication,
                      ),
                      icon: const Icon(Icons.open_in_new_rounded, size: 18),
                      label: Text(s.openShop),
                    ),
                ],
              ),
            ],
          ],
        );
        if (files.isEmpty || store == null) return facts;
        final gallery = DetailPhotos(
          store: store!,
          files: files,
          label: s.bagPhoto,
          aspectRatio: beside ? 0.86 : 4 / 3,
        );
        if (!beside) return Column(children: [gallery, facts]);
        return Row(
          children: [
            Expanded(child: gallery),
            const SizedBox(width: 16),
            Expanded(child: facts),
          ],
        );
      },
    ),
  );
}

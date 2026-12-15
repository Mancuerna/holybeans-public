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
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

/// Keep per-bag prices separate from a single purchase total.
({List<StatItem> bag, List<StatItem> other, String? price}) coffeeDetailStats(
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
  late final dateFormat = DateFormat.yMMMd(deviceLocale.toString());
  String remainingWeight(double gramsLeft) => initial == null
      ? grams(gramsLeft)
      : s.coffeeStockOf(
          formatDecimal(
            gramsLeft,
            pattern: '0.#',
            locale: regionalLocale.toString(),
          ),
          grams(initial),
        );
  final paid = coffee.paidPriceCents;
  final price = paid == null || separatePurchases
      ? null
      : formatEuro(paid / 100, regionalLocale.toString());
  final roast = level == null ? null : roastLevelLabel(s, level);
  return (
    price: price != null && initial != null && pricePerKg != null
        ? s.coffeePurchasePrice(
            price,
            grams(initial),
            formatEuro(pricePerKg, regionalLocale.toString()),
          )
        : price,
    bag: [
      if (stock.lots.isNotEmpty)
        StatItem(s.availableFresh, switch (stock.remainingGrams) {
          final remaining? => remainingWeight(remaining),
          null => s.unknownStock,
        }),
      if (stock.frozen.isNotEmpty)
        StatItem(s.frozen, grams(stock.frozenGrams), frozen: true),
      for (final roastDate in roastDates)
        StatItem(
          roast == null
              ? beanDetailLabel(s.roastDate)
              : s.coffeeRoast(
                  s.localeName == 'es' ? roast.toLowerCase() : roast,
                ),
          dateFormat.format(roastDate),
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
            if (coffee.isDecaf)
              Text(
                s.decaf,
                key: const ValueKey('coffee-decaf-chip'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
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
            SizedBox(width: box.maxWidth * 0.39, child: gallery),
            const SizedBox(width: 20),
            Expanded(child: facts),
          ],
        );
      },
    ),
  );
}

/// A link can be saved even if the price is unknown or recorded per bag.
class CoffeePurchase extends StatelessWidget {
  const CoffeePurchase({super.key, required this.price, required this.shopUrl});
  final String? price;
  final String? shopUrl;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    if (price == null && shopUrl == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  s.coffeePurchase,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (shopUrl case final url?)
                  TextButton.icon(
                    key: const ValueKey('coffee-shop-link'),
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      foregroundColor: theme.colorScheme.primary,
                    ),
                    onPressed: () => launchUrl(
                      Uri.parse(url),
                      mode: LaunchMode.externalApplication,
                    ),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: Text(s.openShop),
                  ),
              ],
            ),
          ),
          if (price case final text?) ...[
            if (shopUrl == null) const SizedBox(height: 8),
            Text(text, style: theme.textTheme.bodyLarge),
          ],
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/coffee_freshness.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/domain/altitude.dart';
import 'package:holybeans/domain/coffee_countries.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/beans/bean_menu.dart';
import 'package:holybeans/ui/beans/freshness_widgets.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/frozen_stock_badge.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/core/semantic_colors.dart';
import 'package:holybeans/ui/core/settle_in.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:intl/intl.dart';

/// A coffee in the Beans list. Informative cards show the bag photo,
/// origin with flags, stock, freezer, roast, freshness phase, brews and
/// flavour notes. Both densities share a heading and aligned facts.
class BeanCard extends StatelessWidget {
  const BeanCard({
    super.key,
    required this.coffee,
    required this.data,
    required this.actions,
    this.compact = true,
    required this.onSelect,
  });

  final Coffee coffee;
  final JournalData data;
  final JournalActions actions;
  final VoidCallback onSelect;
  final bool compact;

  // A new coffee settles like a bag on the scale: its stock runs up to
  // what it weighs.
  @override
  Widget build(BuildContext context) => SettleIn(
    id: coffee.id,
    createdAtMs: coffee.createdAtMs,
    builder: (context, reveal, fill) {
      final facts = _BeanFacts(coffee, data, actions.read.portions);
      return SettleIn.open(
        reveal,
        _BeanTile(
          facts: facts,
          data: data,
          actions: actions,
          compact: compact,
          fill: fill,
          onSelect: onSelect,
        ),
      );
    },
  );
}

/// What the cards say about a coffee: its origins, active bags, freezer
/// and brews.
class _BeanFacts {
  _BeanFacts(this.coffee, JournalData data, List<FrozenPortion> portions)
    : components = data.componentsOf(coffee.id),
      stock = CoffeeStock(
        lots: data.activeLotsOf(coffee.id),
        portions: portions,
        adjustments: data.adjustments,
      ),
      hasPurchases = data.lots.any(
        (lot) => lot.coffeeId == coffee.id && lot.separatePurchase == true,
      ),
      brewCount = data.brewCount(coffee.id);

  final Coffee coffee;
  final List<CoffeeComponent> components;
  final CoffeeStock stock;
  final int brewCount;
  final bool hasPurchases;

  bool get canDelete =>
      !hasPurchases &&
      brewCount == 0 &&
      coffee.mixedAtMs == null &&
      !stock.adjustments.any(
        (row) => row.coffeeId == coffee.id && row.blendLotId != null,
      );
  String get flags => components
      .map((component) => coffeeCountryFor(component.country)?.flag)
      .whereType<String>()
      .toSet()
      .join(' ');

  /// Country and region of each origin, separated by " / ".
  String get origin => components
      .map(
        (component) => [component.country, component.region]
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .join(', '),
      )
      .where((text) => text.isNotEmpty)
      .join(' / ');

  late final referenceBag = referenceFreshnessBag(stock.lots);
  DateTime? get roastDate => DateTime.tryParse(referenceBag?.roastDate ?? '');

  int? get roastAge => switch (roastDate) {
    final date? => daysSinceRoast(date, DateTime.now()),
    null => null,
  };

  /// Stock fill from 0 to 1, when both bought and left are known.
  double? get stockLevel {
    final initial = stock.initialGrams;
    final remaining = stock.remainingGrams;
    if (initial == null || remaining == null || initial <= 0) return null;
    // All that is left is frozen: an empty bar would read as none left.
    if (remaining <= 0 && stock.frozen.isNotEmpty) return null;
    return (remaining / initial).clamp(0.0, 1.0);
  }
}

class _BeanTile extends StatelessWidget {
  const _BeanTile({
    required this.facts,
    required this.data,
    required this.actions,
    required this.compact,
    required this.fill,
    required this.onSelect,
  });

  final bool compact;
  final _BeanFacts facts;
  final JournalData data;
  final JournalActions actions;
  final VoidCallback onSelect;

  /// How far the stock has run up while the card settles.
  final double fill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final coffee = facts.coffee;
    final origin = compact ? '' : facts.origin;
    final flags = compact ? '' : facts.flags;
    final farmDetails = compact
        ? ''
        : originDetails(
            facts.components,
            AppLocalizations.of(context).localeName,
          );
    final flavor = coffee.flavorProfile;
    return Card(
      key: ValueKey('bean-card-${coffee.id}'),
      child: Semantics(
        onLongPressHint: AppLocalizations.of(context).selectCoffees,
        child: InkWell(
          customBorder: theme.cardTheme.shape,
          onTap: () => actions.navigation.showCoffeeDetails(coffee, data),
          onLongPress: onSelect,
          child: Stack(
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(16, 6, 16, compact ? 9 : 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Heading(
                      facts: facts,
                      data: data,
                      actions: actions,
                      compact: compact,
                    ),
                    if (origin.isNotEmpty) ...[
                      const SizedBox(height: 7),
                      Text.rich(
                        key: ValueKey('bean-origin-${coffee.id}'),
                        TextSpan(
                          children: [
                            if (flags.isNotEmpty)
                              TextSpan(text: '$flags  ', semanticsLabel: ''),
                            TextSpan(text: origin),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colors.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                    if (farmDetails.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        farmDetails,
                        key: ValueKey('bean-farm-${coffee.id}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                    _BeanFactsPanel(
                      facts: facts,
                      compact: compact,
                      freshness: compact
                          ? null
                          : actions.read.freshnessToday(coffee),
                      fill: fill,
                    ),
                    if (!compact && flavor != null && flavor.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      FlavorNotes(profile: flavor, compact: true),
                    ],
                  ],
                ),
              ),
              PositionedDirectional(
                top: 0,
                end: 4,
                child: BeanMenu(
                  coffee: coffee,
                  canDelete: facts.canDelete,
                  actions: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Both densities reserve two lines for the name. The rating and menu
/// share the roaster line so even long titles get the full width below it.
class _Heading extends StatelessWidget {
  const _Heading({
    required this.facts,
    required this.data,
    required this.actions,
    required this.compact,
  });

  final _BeanFacts facts;
  final JournalData data;
  final JournalActions actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final coffee = facts.coffee;
    final theme = Theme.of(context);
    final roaster = [
      if (compact) facts.flags,
      coffee.roaster,
    ].where((value) => value.isNotEmpty).join(' ');
    final title = theme.textTheme.titleMedium!.copyWith(
      fontWeight: FontWeight.w700,
      height: 1.18,
    );
    final scaler = MediaQuery.textScalerOf(context);
    final line = scaler.scale(title.fontSize!) * title.height!;
    final ratingStyle = theme.textTheme.titleLarge!;
    final headerHeight =
        scaler.scale(ratingStyle.fontSize!) * ratingStyle.height!;
    final label = Text(
      roaster,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: theme.textTheme.bodySmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    return Row(
      children: [
        if (compact ? null : (actions.read.photos, data.coverOf(coffee.id))
            case (final store?, final photo?))
          Padding(
            padding: const EdgeInsets.only(right: 10, top: 4),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: Image.file(
                store.file(photo),
                key: ValueKey('bean-thumb-${coffee.id}'),
                width: 56,
                height: 64,
                fit: BoxFit.cover,
                cacheWidth: 168,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) =>
                    const SizedBox(width: 56, height: 64),
              ),
            ),
          ),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                constraints: BoxConstraints(
                  minHeight: headerHeight.ceilToDouble(),
                ),
                padding: const EdgeInsetsDirectional.only(end: 36),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final rating = coffee.rating;
                    final brand = Row(
                      children: [
                        if (coffee.isFavorite) const _FavoriteIcon(),
                        Expanded(child: label),
                      ],
                    );
                    if (rating == null) return brand;
                    final score = _CoffeeRating(rating);
                    if (box.maxWidth < scaler.scale(14) * 10) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [brand, score],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: brand),
                        score,
                      ],
                    );
                  },
                ),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: 2 * line),
                child: Text(
                  coffee.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: title,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BeanFactsPanel extends StatelessWidget {
  const _BeanFactsPanel({
    required this.facts,
    required this.compact,
    required this.freshness,
    required this.fill,
  });

  final _BeanFacts facts;
  final bool compact;
  final FreshnessToday? freshness;

  /// How far the stock has run up while the card settles.
  final double fill;

  Widget? _weight(BuildContext context, String? frozen) {
    final stock = facts.stock;
    final remaining = stock.remainingGrams;
    if (!compact) {
      return remaining == null
          ? null
          : _Stock(
              remaining: remaining,
              initial: stock.initialGrams,
              fill: fill,
            );
    }
    if (remaining == null && frozen == null) return null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        if (remaining != null)
          Text(
            formatGrams(remaining, regionalLocale.toString()),
            style: AppTheme.figures(Theme.of(context).textTheme.titleMedium),
          ),
        if (frozen != null)
          FrozenStockBadge(
            state: frozenStockState(remaining, stock.frozenGrams),
            weight: frozen,
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final coffee = facts.coffee;
    final stock = facts.stock;
    final locale = regionalLocale.toString();
    final age = stock.frozenOnlyAge ?? facts.roastAge;
    final roastLevel = compact || coffee.roastLevel == null
        ? null
        : roastLevelLabel(s, coffee.roastLevel!);
    final roast = [
      ?roastLevel,
      if (age != null)
        '$age d'
      else if (facts.roastDate case final date?)
        formatRegionalDate(date, regionalLocale),
    ];
    final archived = coffee.archivedAtMs;
    final date = archived == null
        ? null
        : DateFormat.yMMM(s.localeName)
              .format(DateTime.fromMillisecondsSinceEpoch(archived));
    final frozen = stock.frozenGrams > 0
        ? formatGrams(stock.frozenGrams, locale)
        : null;
    final stockLevel = compact ? null : facts.stockLevel;
    final summary = _FactRow(
      leading: _weight(context, frozen),
      middle: compact && date != null
          ? CardFact(
              Icons.archive_outlined,
              date,
              semanticLabel: s.archivedOn(date),
            )
          : null,
      trailing: roast.isEmpty
          ? null
          : CardFact(
              Icons.local_fire_department_outlined,
              roast.join(' · '),
              semanticLabel: [
                ?roastLevel,
                if (stock.frozenOnlyAge case final days?)
                  s.frozenAtAge(days)
                else if (age != null)
                  s.roastedDaysAgo(age)
                else
                  roast.last,
              ].join(', '),
            ),
    );
    if (compact) {
      return summary.empty
          ? const SizedBox.shrink()
          : Column(children: [const Divider(height: 15), summary]);
    }
    // How long the oldest portion has waited, next to how old it went in.
    final frozenDays =
        [
          for (final portion in stock.frozen)
            if (DateTime.tryParse(portion.frozenDate) case final date?)
              DateUtils.dateOnly(DateTime.now())
                  .difference(DateUtils.dateOnly(date))
                  .inDays,
        ].fold<int?>(
          null,
          (most, days) => most == null || days > most ? days : most,
        );
    final frozenOnlyAge = stock.frozenOnlyAge;
    final brewCount = facts.brewCount;
    final consumed = switch (stock.consumedGrams) {
      final grams? when grams > 0 => formatGrams(
        grams,
        regionalLocale.toString(),
      ),
      _ => null,
    };
    final activity = _FactRow(
      leading: freshness == null
          ? null
          : _FreshnessChip(
              key: ValueKey('bean-freshness-${coffee.id}'),
              phase: freshness!.phase,
              style: freshness!.style,
            ),
      trailing: brewCount == 0
          ? null
          : CardFact(
              Icons.coffee_outlined,
              [s.brewsCount(brewCount), ?consumed].join(' · '),
              semanticLabel: [
                s.brewsCount(brewCount),
                if (consumed != null) '${s.consumed}: $consumed',
              ].join(', '),
            ),
    );
    final frozenSummary = frozen == null
        ? null
        : s.frozenSummary(frozen, stock.frozen.length);
    final extras = [
      if (facts.referenceBag case final bag?
          when stock.lots.length > 1 && freshness != null)
        CardFact(Icons.inventory_2_outlined, bagLabel(bag, s)),
      if (frozenSummary != null)
        CardFact(
          Icons.ac_unit_rounded,
          frozenSummary,
          semanticLabel: '${s.frozen}: $frozenSummary',
          color: frozenColor(context),
        ),
      if (frozenOnlyAge != null)
        CardFact(
          Icons.timelapse_rounded,
          [
            s.frozenAtAge(frozenOnlyAge),
            if (frozenDays case final days?)
              days == 0
                  ? s.homeFrozenToday
                  : s.inFreezerFor(dayOrWeekSpan(s, days)),
          ].join(', '),
        ),
      if (coffee.isDecaf) CardFact(Icons.bedtime_outlined, s.decaf),
      if (date != null)
        CardFact(
          Icons.archive_outlined,
          date,
          semanticLabel: s.archivedOn(date),
        ),
    ];
    if (summary.empty && activity.empty && extras.isEmpty) {
      return const SizedBox.shrink();
    }
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 16),
        if (!summary.empty) summary,
        if (stockLevel != null) ...[
          const SizedBox(height: 5),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              key: ValueKey('bean-stock-${coffee.id}'),
              value: stockLevel * fill,
              borderRadius: BorderRadius.circular(4),
              minHeight: 3,
              color: colors.onSurfaceVariant,
              backgroundColor: colors.outlineVariant,
            ),
          ),
        ],
        if (!activity.empty) ...[
          if (!summary.empty) const SizedBox(height: 7),
          activity,
        ],
        if (extras.isNotEmpty) ...[
          if (!summary.empty || !activity.empty) const SizedBox(height: 5),
          Wrap(spacing: 12, runSpacing: 4, children: extras),
        ],
      ],
    );
  }
}

/// Switch the entire row at a common width, never based on a single
/// coffee's name, weight or roast description.
class _FactRow extends StatelessWidget {
  const _FactRow({this.leading, this.middle, this.trailing});
  final Widget? leading;
  final Widget? middle;
  final Widget? trailing;

  bool get empty => leading == null && middle == null && trailing == null;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (leading == null && trailing == null && middle != null) {
        return Align(alignment: Alignment.centerLeft, child: middle);
      }
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (box.maxWidth < 218 * scale) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [?leading, ?middle, ?trailing],
        );
      }
      return Row(
        children: [
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: leading),
          ),
          if (middle != null)
            Expanded(child: Center(child: middle))
          else
            const SizedBox(width: 6),
          Expanded(
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      );
    },
  );
}

class _Stock extends StatelessWidget {
  const _Stock({
    required this.remaining,
    required this.initial,
    required this.fill,
  });
  final double remaining;
  final double? initial;
  final double fill;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final locale = regionalLocale.toString();
    final grams = formatGrams(remaining, locale);
    final total = initial;
    Widget value(double amount) => Text.rich(
      TextSpan(
        text: total == null
            ? formatGrams(amount, locale)
            : formatDecimal(amount, pattern: '0.#', locale: locale),
        children: [
          if (total != null)
            TextSpan(
              text: ' / ${formatGrams(total, locale)}',
              style: AppTheme.figures(theme.textTheme.titleMedium)
                  .copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
        ],
      ),
      style: AppTheme.figures(theme.textTheme.titleLarge),
    );
    return Semantics(
      label: '${AppLocalizations.of(context).remaining}: $grams',
      excludeSemantics: true,
      child: fill >= 1
          ? value(remaining)
          : Stack(
              children: [
                Opacity(opacity: 0, child: value(remaining)),
                value(settledShare(remaining, fill)),
              ],
            ),
    );
  }
}

/// The freshness phase for the style last brewed, in its colour.
class _FreshnessChip extends StatelessWidget {
  const _FreshnessChip({super.key, required this.phase, required this.style});

  final FreshnessPhase phase;
  final BrewStyle style;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final color = freshnessPhaseColor(context, phase);
    final label = freshnessPhaseLabel(s, phase);
    final styleName = brewStyleLabel(s, style);
    final textStyle = Theme.of(context).textTheme.labelLarge;
    // The phase in its colour, then the style it was judged for.
    return Semantics(
      label: '${s.freshness}: $label, $styleName',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timelapse_rounded, size: 17, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: label,
                    style: TextStyle(color: color, fontWeight: FontWeight.w600),
                  ),
                  TextSpan(
                    text: '  $styleName',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              style: textStyle,
            ),
          ),
        ],
      ),
    );
  }
}

class _FavoriteIcon extends StatelessWidget {
  const _FavoriteIcon();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: Icon(
      Icons.favorite_rounded,
      size: 18,
      color: Theme.of(context).colorScheme.primary,
      semanticLabel: AppLocalizations.of(context).favorite,
    ),
  );
}

class _CoffeeRating extends StatelessWidget {
  const _CoffeeRating(this.rating);

  final double rating;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return RatingBadge(
      rating: rating,
      localeName: regionalLocale.toString(),
      semanticLabel:
          '${s.rating}: ${formatDecimal(rating, pattern: '0.#', locale: regionalLocale.toString())} / 10',
    );
  }
}

/// Variety, process, altitude and producer of each origin, separated by
/// " / " in the same order as the origin line.
String originDetails(List<CoffeeComponent> components, String locale) {
  return components
      .map(
        (component) => [
          component.variety,
          component.process,
          altitudeLabel(component.altitudeMeters, component.altitudeMaxMeters),
          component.producer,
        ].whereType<String>().where((text) => text.isNotEmpty).join(', '),
      )
      .where((text) => text.isNotEmpty)
      .join(' / ');
}

/// A small icon-and-text chip on a bean card.
class CardFact extends StatelessWidget {
  const CardFact(
    this.icon,
    this.text, {
    super.key,
    this.color,
    this.semanticLabel,
  });

  final IconData icon;
  final String text;
  final Color? color;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = color ?? theme.colorScheme.onSurfaceVariant;
    final fact = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 17, color: ink),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(color: ink),
          ),
        ),
      ],
    );
    return semanticLabel == null
        ? fact
        : Semantics(label: semanticLabel, excludeSemantics: true, child: fact);
  }
}

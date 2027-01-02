import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/freezer_repository.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_summary.dart';
import 'package:holybeans/ui/beans/bean_detail_section.dart';
import 'package:holybeans/ui/beans/blend_composition.dart';
import 'package:holybeans/ui/beans/coffee_bags.dart';
import 'package:holybeans/ui/beans/coffee_detail_profile.dart';
import 'package:holybeans/ui/beans/coffee_details_header.dart';
import 'package:holybeans/ui/beans/freezer_widgets.dart';
import 'package:holybeans/ui/beans/live_freshness_section.dart';
import 'package:holybeans/ui/beans/stock_adjustment_section.dart';
import 'package:holybeans/ui/brews/brew_card.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/labels/label_print_flow.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';

/// Opens the bottom sheet with everything about [coffee].
void showCoffeeDetailsSheet(
  BuildContext context,
  JournalActions actions,
  Coffee coffee,
  JournalData data,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) =>
      CoffeeDetailsSheet(actions: actions, coffee: coffee, data: data),
);

/// A coffee's stock, roast and price, freshness, freezer, origins, notes
/// and recent brews, with favourite, edit, archive and brew actions. Lots
/// and freezer portions stay live while it is open.
class CoffeeDetailsSheet extends StatefulWidget {
  const CoffeeDetailsSheet({
    super.key,
    required this.actions,
    required this.coffee,
    required this.data,
  });

  final JournalActions actions;
  final Coffee coffee;
  final JournalData data;

  @override
  State<CoffeeDetailsSheet> createState() => _CoffeeDetailsSheetState();
}

class _CoffeeDetailsSheetState extends State<CoffeeDetailsSheet> {
  late Coffee coffee = widget.coffee;
  Future<void> refreshCoffee() async {
    final current = await widget.actions.read.queries.coffee(coffee.id);
    if (mounted && current != null) setState(() => coffee = current);
  }

  Future<void> _addBag(double? suggestedGrams) async {
    await showPurchaseEditor(
      context,
      widget.actions,
      coffee,
      suggestedGrams: suggestedGrams,
    );
    if (mounted) await refreshCoffee();
  }

  Future<void> _freeze(List<CoffeeLot> lots) async {
    final actions = widget.actions;
    final s = AppLocalizations.of(context);
    final labels = await showFreezeSheet(
      context,
      actions.commands.freezer,
      lots: lots,
    );
    if (labels != null) {
      actions.navigation.message(
        labels.length == 1
            ? s.frozenSaved(labels.single)
            : s.frozenBatchSaved(labels.length),
      );
    }
  }

  // Opened once, so rebuilding the sheet does not resubscribe.
  late final Stream<List<String>> photos = widget.actions.read.queries
      .watchCoffeePhotos(widget.coffee.id);
  late final Stream<List<CoffeeLot>> lotStream = widget.actions.read.queries
      .watchLots();
  late final Stream<List<FrozenPortion>> portionStream = widget
      .actions
      .read
      .queries
      .watchFrozenPortions();

  late final brewHighlights = widget.actions.read.queries
      .watchCoffeeBrewHighlights(widget.coffee.id);
  late final adjustmentStream = widget.actions.read.queries
      .watchStockAdjustments(coffeeId: widget.coffee.id);

  @override
  Widget build(BuildContext context) => StreamBuilder<List<StockAdjustment>>(
    stream: adjustmentStream,
    initialData: widget.data.adjustments,
    builder: (context, snapshot) => _build(context, snapshot.data ?? const []),
  );

  Widget _build(BuildContext context, List<StockAdjustment> adjustments) {
    final actions = widget.actions;
    final data = widget.data;
    return StreamBuilder<List<CoffeeLot>>(
      stream: lotStream,
      builder: (context, lotSnapshot) => StreamBuilder<List<FrozenPortion>>(
        stream: portionStream,
        initialData: actions.read.portions,
        builder: (context, portionSnapshot) {
          final allLots = lotSnapshot.data ?? data.lots;
          final coffeeLots = allLots
              .where((lot) => lot.coffeeId == coffee.id)
              .toList();
          final lots = coffeeLots
              .where((lot) => lot.archivedAtMs == null)
              .toList();
          final canFreeze =
              coffee.archivedAtMs == null &&
              lots.any((lot) => (unfrozenGrams(lot) ?? 0) > 0);
          final stock = CoffeeStock(
            lots: lots,
            adjustments: adjustments,
            portions: portionSnapshot.data ?? const [],
          );
          final components = data.componentsOf(coffee.id);
          final notes = coffee.notes?.trim() ?? '';
          final s = AppLocalizations.of(context);
          final showBags =
              coffee.mixedAtMs == null &&
              (coffeeLots.length > 1 ||
                  coffeeLots.any((lot) => lot.separatePurchase == true));
          final stats = coffeeDetailStats(
            s,
            coffee,
            stock,
            showBags: showBags,
            brewCount: data.brewCount(coffee.id),
            dose: data.overview?.doses[coffee.id],
          );
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: DetailSheetContent(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CoffeeDetailsHeader(
                        navigation: actions.navigation,
                        commands: actions.commands,
                        coffee: coffee,
                      ),
                      CoffeeDetailProfile(
                        components: components,
                        coffee: coffee,
                      ),
                      const SizedBox(height: 4),
                      BagSummary(
                        stream: photos,
                        store: actions.read.photos,
                        items: stats.bag,
                      ),
                      const SizedBox(height: 8),
                      StockAdjustmentSection(
                        onAddBag: coffee.mixedAtMs != null
                            ? null
                            : () =>
                                  _addBag(coffeeLots.firstOrNull?.initialGrams),
                        onFreeze: canFreeze ? () => _freeze(lots) : null,
                        repository: actions.commands.stockEdits,
                        coffee: coffee,
                        stock: stock,
                        adjustments: adjustments
                            .where((r) => r.coffeeId == coffee.id)
                            .toList(),
                      ),
                      if (showBags)
                        CoffeeBags(
                          refresh: refreshCoffee,
                          portions: portionSnapshot.data ?? const [],
                          coffee: coffee,
                          lots: coffeeLots,
                          actions: actions,
                        )
                      else if (coffee.mixedAtMs != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 16),
                          child: BlendComposition(
                            coffee: coffee,
                            actions: actions,
                            data: data,
                          ),
                        ),
                      const SizedBox(height: 10),
                      LiveFreshnessSection(
                        data: data,
                        coffee: coffee,
                        lots: lots,
                        allLots: allLots,
                        methods: actions.read.methods,
                        frozenAge: stock.frozenOnlyAge,
                        portions: portionSnapshot.data ?? const [],
                      ),
                      _FreezerSection(
                        actions: actions,
                        coffee: coffee,
                        data: data,
                        stock: stock,
                      ),
                      StreamBuilder<List<Brew>>(
                        stream: brewHighlights,
                        builder: (context, snapshot) => _CoffeeBrewHighlights(
                          actions: actions.navigation,
                          journal: actions.read,
                          coffee: coffee,
                          data: data,
                          brews: snapshot.data ?? const [],
                        ),
                      ),
                      CoffeePurchase(
                        price: stats.price,
                        purchaseDate: showBags
                            ? null
                            : coffeeLots.singleOrNull?.purchaseDate,
                        shopUrl: coffee.shopUrl,
                      ),
                      if (notes.isNotEmpty) ...[
                        const SizedBox(height: 16),
                        DetailRow(s.notes, notes, stacked: true),
                      ],
                    ],
                  ),
                ),
              ),
              if (coffee.archivedAtMs == null)
                DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: _CoffeeActions(
                        actions: actions,
                        coffee: coffee,
                        data: data,
                        stock: stock,
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Offers both thaw actions in the footer when all remaining coffee is frozen.
class _CoffeeActions extends StatelessWidget {
  const _CoffeeActions({
    required this.actions,
    required this.coffee,
    required this.data,
    required this.stock,
  });

  final JournalActions actions;
  final Coffee coffee;
  final JournalData data;
  final CoffeeStock stock;

  Future<void> _fromFreezer(BuildContext context, {required bool brew}) async {
    final portions = stock.frozenOldestFirst;
    final note = brew ? AppLocalizations.of(context).onlyFrozenLeft : null;
    final portion = portions.length == 1
        ? portions.single
        : await _choosePortion(context, portions, note: note);
    if (portion == null || !context.mounted) return;
    if (brew) {
      await _thawThenBrew(context, actions, data, coffee, portion, note: note);
    } else {
      await _thawOnly(context, actions, portion);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    const brewKey = ValueKey('brew-with-bean-button');
    if (!stock.onlyFrozen) {
      return FilledButton(
        key: brewKey,
        onPressed: () async {
          Navigator.pop(context);
          await actions.navigation.openBrewForm(
            data.coffees,
            initialCoffeeId: coffee.id,
          );
        },
        child: Text(s.brewWithBean),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton(
          key: const ValueKey('thaw-only-button'),
          onPressed: () => _fromFreezer(context, brew: false),
          child: Text(s.thaw),
        ),
        const SizedBox(height: 4),
        FilledButton(
          key: brewKey,
          onPressed: () => _fromFreezer(context, brew: true),
          child: Text(s.thawAndBrew),
        ),
      ],
    );
  }
}

Future<void> _thawOnly(
  BuildContext context,
  JournalActions actions,
  FrozenPortion portion,
) async {
  final s = AppLocalizations.of(context);
  final grams = await showThawDialog(context, portion);
  if (grams == null) return;
  try {
    await actions.commands.freezer.thawCoffee(portion.id, grams);
  } catch (error, stack) {
    reportError(error, stack);
    if (context.mounted) showOperationError(context, error, s.saveFailed);
    return;
  }
  actions.navigation.message(
    s.thawedSaved(formatGrams(grams, regionalLocale.toString())),
  );
}

/// Opens a brew with the selected dose. Saving the brew deducts the grams
/// from the frozen portion.
Future<void> _thawThenBrew(
  BuildContext context,
  JournalActions actions,
  JournalData data,
  Coffee coffee,
  FrozenPortion portion, {
  String? note,
}) async {
  final grams = await showThawDialog(context, portion, note: note);
  if (grams == null) return;
  if (!context.mounted) return;
  Navigator.pop(context);
  await actions.navigation.openBrewForm(
    data.coffees,
    initialCoffeeId: coffee.id,
    initialLotId: portion.lotId,
    initialDoseGrams: grams,
    initialFrozenSource: FrozenBrewSource(
      portionId: portion.id,
      lotId: portion.lotId,
      grams: grams,
    ),
  );
}

/// Asks which of several frozen portions to thaw, the oldest first.
Future<FrozenPortion?> _choosePortion(
  BuildContext context,
  List<FrozenPortion> portions, {
  String? note,
}) {
  final s = AppLocalizations.of(context);
  final locale = regionalLocale;
  return showDialog<FrozenPortion>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      key: const ValueKey('choose-portion'),
      title: Text(s.thawWhichPortion),
      children: [
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(note),
          ),
        for (final portion in portions)
          SimpleDialogOption(
            key: ValueKey('choose-portion-${portion.id}'),
            onPressed: () => Navigator.pop(dialogContext, portion),
            child: Text(
              s.frozenPortionOption(
                portion.label,
                formatGrams(portion.remainingGrams, regionalLocale.toString()),
                switch (DateTime.tryParse(portion.frozenDate)) {
                  final date? => formatRegionalDate(date, locale),
                  null => portion.frozenDate,
                },
              ),
            ),
          ),
      ],
    ),
  );
}

/// Frozen portions with freeze, thaw, edit and delete.
class _FreezerSection extends StatefulWidget {
  const _FreezerSection({
    required this.actions,
    required this.coffee,
    required this.data,
    required this.stock,
  });

  final JournalActions actions;
  final Coffee coffee;
  final JournalData data;
  final CoffeeStock stock;

  @override
  State<_FreezerSection> createState() => _FreezerSectionState();
}

class _FreezerSectionState extends State<_FreezerSection> {
  JournalActions get actions => widget.actions;
  FreezerRepository get repository => widget.actions.commands.freezer;

  Future<void> _edit(FrozenPortion portion) async {
    final lot = await actions.read.queries.coffeeLot(portion.lotId);
    if (lot == null || !mounted) return;
    await showFreezeSheet(context, repository, lots: [lot], existing: portion);
  }

  Future<void> _delete(FrozenPortion portion) async {
    final s = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${s.deleteFrozenPortion} ${portion.label}'),
        content: portion.remainingGrams > 0
            ? Text(
                s.deleteFrozenPortionWarning(
                  formatGrams(
                    portion.remainingGrams,
                    regionalLocale.toString(),
                  ),
                ),
              )
            : null,
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await repository.deleteFrozenPortion(portion.id);
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) showOperationError(context, error, s.saveFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final stock = widget.stock;
    final active = widget.coffee.archivedAtMs == null;
    final actionsInFooter = active && stock.onlyFrozen;
    final single = stock.frozen.length == 1;
    if (stock.frozen.isEmpty) return const SizedBox.shrink();
    return BeanDetailSection(
      title: s.freezer,
      summary: s.portionCountValue(stock.frozen.length),
      children: [
        for (final portion in stock.frozen)
          FrozenPortionCard(
            // Reset expansion when switching between one and several portions.
            key: ValueKey((portion.id, single)),
            initiallyExpanded: single,
            portion: portion,
            roastDate: stock.roastDateOf(portion),
            onThaw: actionsInFooter
                ? null
                : () => _thawOnly(context, actions, portion),
            onThawAndBrew: active && !actionsInFooter
                ? () => _thawThenBrew(
                    context,
                    actions,
                    widget.data,
                    widget.coffee,
                    portion,
                  )
                : null,
            onPrint: () => showCoffeeLabelPage(
              context,
              actions,
              widget.coffee,
              initialPortionId: portion.id,
            ),
            onEdit: () => _edit(portion),
            onDelete: () => _delete(portion),
          ),
      ],
    );
  }
}

/// Pin each active favourite above the recent brews, showing each brew once.
class _CoffeeBrewHighlights extends StatelessWidget {
  const _CoffeeBrewHighlights({
    required this.actions,
    required this.journal,
    required this.coffee,
    required this.data,
    required this.brews,
  });

  final JournalNavigation actions;
  final JournalRead journal;
  final Coffee coffee;
  final JournalData data;

  /// Newest first.
  final List<Brew> brews;

  @override
  Widget build(BuildContext context) {
    if (brews.isEmpty) return const SizedBox.shrink();
    final s = AppLocalizations.of(context);
    final deviceLocale = regionalLocale;
    final favorites = <Brew>[];
    final recent = <Brew>[];
    for (final brew in brews) {
      if (brew.isFavorite && brew.archivedAtMs == null) {
        favorites.add(brew);
      } else {
        recent.add(brew);
      }
    }
    final theme = Theme.of(context);
    Widget tile(Brew brew, {required bool favorite}) {
      final recipe = brewRecipeParts(
        brew,
        journal.methods,
        deviceLocale.toString(),
        hidden: journal.hiddenParameters,
      );
      final timestamp = formatBrewTimestamp(brew, deviceLocale);
      return KeyedSubtree(
        key: ValueKey(
          'bean-${favorite ? 'favorite' : 'recent'}-brew-${brew.id}',
        ),
        child: ListTile(
          dense: true,
          minTileHeight: 48,
          contentPadding: EdgeInsets.zero,
          leading: favorite
              ? Icon(
                  Icons.favorite_rounded,
                  color: theme.colorScheme.primary,
                  semanticLabel: s.favoriteRecipe,
                )
              : null,
          titleTextStyle: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          title: recipe.isEmpty
              ? Text(brew.methodName)
              : Text.rich(
                  TextSpan(
                    text: brew.methodName,
                    children: [
                      TextSpan(
                        text: ' · $timestamp',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
          subtitle: Text(
            [
              if (recipe.isEmpty) timestamp else ...recipe,
              if (brew.archivedAtMs != null) s.archivedStatus,
            ].join(' · '),
          ),
          trailing: switch (brew.rating) {
            final rating? => RatingBadge(
              rating: rating,
              localeName: regionalLocale.toString(),
              semanticLabel:
                  '${s.rating}: ${formatDecimal(rating, pattern: '0.#', locale: regionalLocale.toString())} / 10',
            ),
            null => const Icon(Icons.chevron_right_rounded),
          },
          onTap: () => actions.showBrewDetails(brew, coffee, data),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (favorites.isNotEmpty)
          BeanDetailSection(
            key: const ValueKey('bean-favorites'),
            title: s.favoriteRecipes,
            summary: favorites.length.toString(),
            children: [
              for (final brew in favorites) tile(brew, favorite: true),
            ],
          ),
        if (recent.isNotEmpty)
          BeanDetailSection(
            key: const ValueKey('bean-recent'),
            title: s.recentBrews,
            summary: recent.length.toString(),
            children: [for (final brew in recent) tile(brew, favorite: false)],
          ),
        if (data.brewCount(coffee.id) > 3)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              key: const ValueKey('bean-see-all-brews'),
              onPressed: () {
                Navigator.pop(context);
                actions.showBrewsOfCoffee(coffee);
              },
              child: Text(s.seeAllBrews(data.brewCount(coffee.id))),
            ),
          ),
      ],
    );
  }
}

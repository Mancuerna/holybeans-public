import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_ratio.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_delete.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/core/settle_in.dart';
import 'package:holybeans/ui/core/swipe_actions.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';

/// The recipe in parts such as "18 g → 288 g", "1:16" and "3:00", without
/// the [hidden] parameters. With [fill] below 1 the output and the time
/// are that share of their value, as they run up when a brew settles.
List<String> brewRecipeParts(
  Brew brew,
  List<BrewMethod> methods,
  String localeName, {
  Set<BrewParameter> hidden = const {},
  double fill = 1,
}) {
  final method = methods.where((row) => row.id == brew.methodId).firstOrNull;
  final water = hidden.contains(BrewParameter.water) ? null : brew.waterGrams;
  final beverage = hidden.contains(BrewParameter.beverage)
      ? null
      : brew.beverageGrams;
  final output = switch (water ?? beverage) {
    final grams? => settledShare(grams, fill),
    null => null,
  };
  final ratio = hidden.contains(BrewParameter.ratio)
      ? null
      : formatBrewRatio(
          methodCategory: method?.category,
          methodName: method?.name ?? brew.methodName,
          doseGrams: brew.doseGrams,
          waterGrams: brew.waterGrams,
          beverageGrams: brew.beverageGrams,
          localeName: localeName,
        );
  final parts = [
    if (brew.doseGrams != null && output != null)
      '${formatGrams(brew.doseGrams!, localeName)} → ${formatGrams(output, localeName)}'
    else if (brew.doseGrams != null)
      formatGrams(brew.doseGrams!, localeName)
    else if (output != null)
      formatGrams(output, localeName),
    ?ratio,
    if (brew.timeSeconds case final seconds?)
      formatDuration((seconds * fill).round()),
  ];
  return parts;
}

/// [brewRecipeParts] as one line of text, e.g. "18 g → 288 g, 1:16, 3:00".
String? brewRecipeLine(
  Brew brew,
  List<BrewMethod> methods,
  String localeName, {
  Set<BrewParameter> hidden = const {},
}) {
  final parts = brewRecipeParts(brew, methods, localeName, hidden: hidden);
  return parts.isEmpty ? null : parts.join(', ');
}

/// The recipe as figures side by side: dose and output, ratio and time.
class BrewRecipeFigures extends StatelessWidget {
  const BrewRecipeFigures(
    this.parts, {
    super.key,
    this.large = false,
    this.semanticLabel,
    this.settled,
  });

  final List<String> parts;

  /// The parts once a settling card has finished, whose widths are kept so
  /// the figures do not shift while they run up.
  final List<String>? settled;

  /// What screen readers hear; the parts by default.
  final String? semanticLabel;

  /// Bigger figures, for full cards.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = AppTheme.figures(
      large ? theme.textTheme.titleLarge : theme.textTheme.titleMedium,
    );
    return Semantics(
      label: semanticLabel ?? parts.join(', '),
      excludeSemantics: true,
      child: Wrap(
        spacing: large ? 20 : 16,
        runSpacing: 2,
        children: [
          for (final (index, part) in parts.indexed)
            SteadyText(
              part,
              settled: settled?.elementAtOrNull(index) ?? part,
              style: style,
            ),
        ],
      ),
    );
  }
}

/// A brew in a list: coffee identity, method, time, recipe and grinder.
/// Opens its details; the menu repeats,
/// rates, edits, shares or archives it.
class BrewCard extends StatelessWidget {
  const BrewCard({
    super.key,
    required this.brew,
    required this.data,
    required this.actions,
    this.showDate = true,
  });

  final Brew brew;
  final JournalData data;
  final JournalActions actions;

  /// Shows the date with the time; lists grouped by day show only the time.
  final bool showDate;

  Future<void> _repeat() =>
      actions.navigation.openBrewForm(data.coffees, seed: brew, repeat: true);

  @override
  Widget build(BuildContext context) => SwipeActions(
    id: brew.id,
    start: SwipeAction(
      icon: Icons.replay_rounded,
      label: AppLocalizations.of(context).repeatBrew,
      primary: true,
      run: _repeat,
    ),
    child: SettleIn(
      id: brew.id,
      createdAtMs: brew.createdAtMs,
      builder: (context, reveal, fill) =>
          SettleIn.open(reveal, _card(context, fill)),
    ),
  );

  Widget _card(BuildContext context, double fill) {
    final s = AppLocalizations.of(context);
    final coffee = data.coffees
        .where((row) => row.id == brew.coffeeId)
        .firstOrNull;
    final deviceLocale = regionalLocale;
    final brewTimestamp = showDate
        ? formatBrewTimestamp(brew, deviceLocale)
        : regionalTimeFormat(deviceLocale.toString())
              .format(DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs));
    final hidden = actions.read.hiddenParameters;
    bool shows(BrewParameter parameter) => !hidden.contains(parameter);
    final recipe = brewRecipeParts(
      brew,
      actions.read.methods,
      regionalLocale.toString(),
      hidden: hidden,
      fill: fill,
    );
    final finalRecipe = fill >= 1
        ? recipe
        : brewRecipeParts(
            brew,
            actions.read.methods,
            regionalLocale.toString(),
            hidden: hidden,
          );
    final processes = data
        .componentsOf(brew.coffeeId)
        .map((component) => component.process?.trim() ?? '')
        .where((process) => process.isNotEmpty)
        .toSet()
        .join(' / ');
    final identity = [
      if (processes.isNotEmpty) processes,
      if (coffee != null && coffee.roaster.trim().isNotEmpty)
        coffee.roaster.trim(),
    ].join(' · ');
    final equipment = _equipmentLine(s, shows);
    final rating = brew.rating == null || !shows(BrewParameter.rating)
        ? null
        : RatingBadge(
            rating: brew.rating!,
            localeName: regionalLocale.toString(),
            semanticLabel:
                '${s.rating}: ${formatDecimal(brew.rating, pattern: '0.#', locale: regionalLocale.toString())} / 10',
          );
    final subtitle = [
      brew.methodName,
      brewTimestamp,
      if (brew.archivedAtMs != null) s.archivedStatus,
      if (brew.stockReviewPending == true) s.stockReviewTitle,
    ].join(' · ');
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final lines = _BrewCardLines(
      brewId: brew.id,
      recipe: recipe,
      settledRecipe: finalRecipe,
      equipment: equipment,
    );
    final repeat = Tooltip(
      message: s.repeatBrew,
      child: FilledButton.tonalIcon(
        onPressed: _repeat,
        icon: const Icon(Icons.replay_rounded),
        label: Text(s.repeatBrew),
      ),
    );
    // The favourite recipe of its coffee and method.
    final favoriteStar = brew.isFavorite
        ? WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(
                Icons.favorite_rounded,
                key: ValueKey('brew-favorite-${brew.id}'),
                size: 18,
                color: theme.colorScheme.primary,
                semanticLabel: s.favoriteRecipe,
              ),
            ),
          )
        : null;
    // A shortcut to Edit, which the menu also has; screen readers hear it.
    void onLongPress() => _onAction(context, 'edit', coffee);
    return Card(
      key: ValueKey('brew-card-${brew.id}'),
      color: brew.isFavorite ? theme.colorScheme.primaryContainer : null,
      child: Semantics(
        onLongPressHint: s.editBrew,
        child: InkWell(
          customBorder: theme.cardTheme.shape,
          onTap: () => actions.navigation.showBrewDetails(brew, coffee, data),
          onLongPress: onLongPress,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              subtitle,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text.rich(
                              TextSpan(
                                children: [
                                  ?favoriteStar,
                                  TextSpan(text: coffee?.name ?? '—'),
                                ],
                              ),
                              // Two lines at most, also with large text.
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            if (identity.isNotEmpty)
                              Text(identity, style: muted),
                          ],
                        ),
                      ),
                    ),
                    if (rating != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6, left: 8),
                        child: rating,
                      ),
                    _actionsMenu(context, coffee),
                  ],
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (recipe.isNotEmpty || equipment.isNotEmpty)
                        const Divider(height: 18),
                      LayoutBuilder(
                        builder: (context, box) =>
                            box.maxWidth <
                                MediaQuery.textScalerOf(context).scale(296)
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [lines, repeat],
                              )
                            : Row(
                                children: [
                                  Expanded(child: lines),
                                  const SizedBox(width: 6),
                                  repeat,
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Grinder and setting, respecting hidden parameters.
  String _equipmentLine(
    AppLocalizations s,
    bool Function(BrewParameter parameter) shows,
  ) {
    final grinderName = shows(BrewParameter.grinder)
        ? brew.grinderName?.trim()
        : null;
    final grindSetting = shows(BrewParameter.grindSetting)
        ? brew.grindSetting?.trim()
        : null;
    return [
      if (brew.isPreGround && shows(BrewParameter.grinder))
        s.preGround
      else if (!brew.isPreGround) ...[
        if (grinderName != null && grinderName.isNotEmpty) grinderName,
        if (grindSetting != null && grindSetting.isNotEmpty) grindSetting,
      ],
    ].join(' · ');
  }

  Widget _actionsMenu(BuildContext context, Coffee? coffee) {
    final s = AppLocalizations.of(context);
    return IconButton(
      key: ValueKey('brew-menu-${brew.id}'),
      tooltip: s.actions,
      icon: const Icon(Icons.more_vert),
      onPressed: () async {
        final archived = brew.archivedAtMs != null;
        final value = await showJournalSheet<String>(
          context,
          (_) => JournalSheet(
            title: coffee?.name ?? brew.methodName,
            subtitle: coffee == null ? '' : brew.methodName,
            children: [
              JournalAction('repeat', s.repeatBrew, Icons.replay_rounded),
              JournalAction('rate', s.rateBrew, Icons.star_outline_rounded),
              JournalAction('edit', s.editBrew, Icons.edit_outlined),
              if (brew.stockReviewPending != true &&
                  coffee?.archivedAtMs == null &&
                  brew.archivedByCoffee != true &&
                  brew.lotId != null &&
                  actions.read.portions.any(
                    (p) =>
                        p.lotId == brew.lotId &&
                        (p.remainingGrams > 0 || p.id == brew.frozenPortionId),
                  ))
                JournalAction(
                  'source',
                  s.changeDoseSource,
                  Icons.swap_horiz_rounded,
                ),
              const Divider(),
              JournalAction('share', s.shareText, Icons.ios_share_rounded),
              JournalAction(
                'compare',
                s.compareBrews,
                Icons.compare_arrows_rounded,
                key: ValueKey('brew-compare-${brew.id}'),
              ),
              if (brew.methodId != null)
                JournalAction(
                  'favorite',
                  brew.isFavorite
                      ? s.unmarkFavoriteRecipe
                      : s.markFavoriteRecipe,
                  brew.isFavorite
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                ),
              if (brew.archivedByCoffee != true || canDeleteBrew(brew, coffee))
                const Divider(),
              if (brew.archivedByCoffee != true)
                JournalAction(
                  'archive',
                  archived ? s.unarchiveBrew : s.archiveBrew,
                  archived ? Icons.unarchive_outlined : Icons.archive_outlined,
                ),
              if (canDeleteBrew(brew, coffee))
                JournalAction(
                  'delete',
                  s.deleteBrew,
                  Icons.delete_outline_rounded,
                  key: ValueKey('brew-delete-${brew.id}'),
                  destructive: true,
                ),
            ],
          ),
        );
        if (context.mounted && value != null) _onAction(context, value, coffee);
      },
    );
  }

  void _onAction(BuildContext context, String value, Coffee? coffee) {
    switch (value) {
      case 'repeat':
        _repeat();
      case 'rate':
        actions.commands.rateBrew(brew, coffee);
      case 'favorite':
        actions.commands.setBrewFavorite(brew, favorite: !brew.isFavorite);
      case 'edit':
        actions.navigation.openBrewForm(data.coffees, existing: brew);
      case 'source':
        actions.navigation.openBrewForm(
          data.coffees,
          existing: brew,
          editDoseSource: true,
        );
      case 'share':
        if (coffee != null) {
          actions.commands.shareBrew(
            brew,
            coffee,
            data.componentsOf(coffee.id),
          );
        }
      case 'compare':
        actions.navigation.compareBrew(brew, data);
      case 'archive':
        actions.commands.archiveBrew(brew);
      case 'delete':
        deleteBrewAfterConfirming(context, actions, brew);
    }
  }
}

/// Coffee identity, method and time, recipe and grinder below the title.
class _BrewCardLines extends StatelessWidget {
  const _BrewCardLines({
    required this.brewId,
    required this.recipe,
    required this.settledRecipe,
    required this.equipment,
  });

  final String brewId;
  final List<String> recipe;

  /// The finished recipe: its width is kept and screen readers hear it
  /// while the figures run up.
  final List<String> settledRecipe;
  final String equipment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (recipe.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: BrewRecipeFigures(
              recipe,
              key: ValueKey('brew-recipe-$brewId'),
              semanticLabel: settledRecipe.join(', '),
              settled: settledRecipe,
            ),
          ),
        if (equipment.isNotEmpty)
          Text(
            equipment,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
      ],
    );
  }
}

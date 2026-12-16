import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_card_equipment.dart';
import 'package:holybeans/ui/brews/brew_card_heading.dart';
import 'package:holybeans/ui/brews/brew_card_recipe.dart';
import 'package:holybeans/ui/brews/brew_delete.dart';
import 'package:holybeans/ui/core/app_theme.dart';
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
}) =>
    BrewRecipe(brew, methods, localeName, hidden, waterFirst: true).parts(fill);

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
  const BrewRecipeFigures(this.parts, {super.key, this.large = false});

  final List<String> parts;

  /// Bigger figures, for full cards.
  final bool large;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = AppTheme.figures(
      large ? theme.textTheme.titleLarge : theme.textTheme.titleMedium,
    );
    return Semantics(
      label: parts.join(', '),
      excludeSemantics: true,
      child: Wrap(
        spacing: large ? 20 : 16,
        runSpacing: 2,
        children: [for (final part in parts) Text(part, style: style)],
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
    child: SettleIn.card(
      id: brew.id,
      createdAtMs: brew.createdAtMs,
      builder: _card,
    ),
  );

  Widget _card(BuildContext context, Animation<double> fill) {
    final s = AppLocalizations.of(context);
    final coffee = data.coffeeById(brew.coffeeId);
    final hidden = actions.read.hiddenParameters;
    final recipe = BrewRecipe(
      brew,
      actions.read.methods,
      regionalLocale.toString(),
      hidden,
    );
    final processes = data
        .componentsOf(brew.coffeeId)
        .map((component) => component.process?.trim() ?? '')
        .where((process) => process.isNotEmpty)
        .toSet()
        .join(' / ');
    return Card(
      key: ValueKey('brew-card-${brew.id}'),
      child: Semantics(
        onLongPressHint: s.editBrew,
        child: InkWell(
          customBorder: Theme.of(context).cardTheme.shape,
          onTap: () => actions.navigation.showBrewDetails(brew, coffee, data),
          onLongPress: () => _onAction(context, 'edit', coffee),
          child: Stack(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 7, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BrewCardHeading(
                      brew: brew,
                      coffee: coffee,
                      process: processes,
                      showDate: showDate,
                      showRating: !hidden.contains(BrewParameter.rating),
                    ),
                    const Divider(height: 17),
                    BrewCardRecipe(recipe: recipe, fill: fill),
                    BrewCardEquipment(
                      brew: brew,
                      espresso: recipe.espresso,
                      hidden: hidden,
                      onRepeat: _repeat,
                    ),
                  ],
                ),
              ),
              PositionedDirectional(
                top: 0,
                end: 0,
                child: _actionsMenu(context, coffee),
              ),
            ],
          ),
        ),
      ),
    );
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

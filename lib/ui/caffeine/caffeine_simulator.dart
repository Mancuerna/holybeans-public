import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/monochrome_emoji.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

class CaffeineScenario {
  const CaffeineScenario(this.recipe, this.percent);
  final CaffeineRecipe recipe;
  final int percent;
  double get mg => recipe.amount.mg * percent / 100;
}

String _recipeDetails(CaffeineRecipe recipe) {
  final locale = regionalLocale.toString();
  return [
    if (recipe.coffee != null) recipe.method,
    formatGrams(recipe.dose, locale),
    if (recipe.beverage case final grams?) '→ ${formatGrams(grams, locale)}',
  ].join(' · ');
}

Future<CaffeineScenario?> chooseCaffeineRecipe(
  BuildContext context,
  JournalQueries queries,
  CaffeineTimeline timeline,
  int initialShare,
) {
  final recipes = queries.caffeineRecipes(timeline.now);
  return showModalBottomSheet<CaffeineScenario>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: FractionallySizedBox(
        heightFactor: .93,
        child: FutureBuilder(
          future: recipes,
          builder: (context, snapshot) => _RecipeList(
            timeline: timeline,
            recipes: snapshot.data,
            failed: snapshot.hasError,
            initialShare: initialShare,
          ),
        ),
      ),
    ),
  );
}

class _RecipeList extends StatefulWidget {
  const _RecipeList({
    required this.timeline,
    required this.recipes,
    required this.failed,
    required this.initialShare,
  });
  final CaffeineTimeline timeline;
  final List<CaffeineRecipe>? recipes;
  final bool failed;
  final int initialShare;

  @override
  State<_RecipeList> createState() => _RecipeListState();
}

class _RecipeListState extends State<_RecipeList> {
  late int percent = widget.initialShare;
  String search = '';

  @override
  Widget build(BuildContext context) {
    final t = widget.timeline;
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    CaffeineRecipe example(
      String method,
      double dose, {
      double? beverage,
      bool decaf = false,
    }) => CaffeineRecipe(
      method: method,
      dose: dose,
      beverage: beverage,
      amount: Caffeine.estimate(
        method: method,
        dose: dose,
        beverage: beverage,
        decafPercent: decaf ? 100 : 0,
      )!,
    );
    final seen = <(String?, String, double, double?, double)>{};
    final groups = <String, List<CaffeineRecipe>>{
      s.favoriteRecipes: [],
      s.recentBrews: [],
      s.caffeineQuick: [
        example('Espresso', 18, beverage: 36),
        example('V60', 15),
        example(s.decaf, 18, decaf: true),
      ],
    };
    for (final r in widget.recipes ?? const <CaffeineRecipe>[]) {
      if (seen.add((r.coffee, r.method, r.dose, r.beverage, r.amount.mg))) {
        groups[r.favorite ? s.favoriteRecipes : s.recentBrews]!.add(r);
      }
    }
    final entries = <Object>[];
    for (final group in groups.entries) {
      final matched = group.value.where(
        (r) => '${r.coffee ?? ''} ${r.method}'.toLowerCase().contains(search),
      );
      if (matched.isNotEmpty) entries.addAll([group.key, ...matched]);
    }
    final bedLabel = [
      if (!DateUtils.isSameDay(t.now, t.bedtime)) s.caffeineTomorrow,
      formatRegionalTime(t.bedtime, regionalLocale),
    ].join(' · ');
    return SafeArea(
      top: false,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: entries.length + 1,
        itemBuilder: (context, index) {
          if (index == 0) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(s.caffeineWhatIf, style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(s.caffeineSimHint),
                const SizedBox(height: 12),
                Text(
                  '${s.caffeineBaseline} · $bedLabel · ${remainingMg(t, t.bedtime)}',
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colors.primary,
                  ),
                ),
                if (t.log.missingRecent > 0) Text(s.caffeinePartial),
                const SizedBox(height: 12),
                Text(s.caffeinePortion, style: theme.textTheme.labelLarge),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final share in [100, 50, 25])
                      ChoiceChip(
                        label: Text('$share%'),
                        selected: percent == share,
                        onSelected: (_) => setState(() => percent = share),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                if (widget.failed)
                  Text(s.dataError)
                else if (widget.recipes == null)
                  const LinearProgressIndicator()
                else if (widget.recipes!.isNotEmpty)
                  TextField(
                    onChanged: (v) =>
                        setState(() => search = v.trim().toLowerCase()),
                    decoration: InputDecoration(
                      prefixIcon: const Icon(Icons.search),
                      hintText: s.caffeineSearch,
                    ),
                  ),
                if (entries.isEmpty) Text(s.caffeineNoRecipes),
              ],
            );
          }
          final entry = entries[index - 1];
          if (entry is String) {
            return Padding(
              padding: const EdgeInsets.only(top: 18, bottom: 4),
              child: Text(entry, style: theme.textTheme.titleSmall),
            );
          }
          final r = entry as CaffeineRecipe;
          final scenario = CaffeineScenario(r, percent);
          final forecast = caffeineMg(t.bedtimeWith(scenario.mg));
          return Column(
            children: [
              InkWell(
                onTap: () => Navigator.pop(context, scenario),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        r.coffee ?? r.method,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(_recipeDetails(r), style: theme.textTheme.bodySmall),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 12,
                        runSpacing: 4,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          _Reading(
                            '☕',
                            s.caffeineCup,
                            caffeineMg(scenario.mg),
                            colors.onSurfaceVariant,
                          ),
                          _Reading(
                            '🌙',
                            s.caffeineBed,
                            forecast,
                            colors.tertiary,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const Divider(),
            ],
          );
        },
      ),
    );
  }
}

class _Reading extends StatelessWidget {
  const _Reading(this.symbol, this.label, this.value, this.color);
  final String symbol;
  final String label;
  final String value;
  final Color color;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      MonochromeEmoji(symbol, size: 19, semanticLabel: label),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          value,
          style: AppTheme.figures(Theme.of(context).textTheme.titleMedium)
              .copyWith(color: color),
        ),
      ),
    ],
  );
}

class CaffeineComparison extends StatelessWidget {
  const CaffeineComparison({
    super.key,
    required this.simulation,
    required this.timeline,
    required this.bedLabel,
    required this.onClear,
    required this.onChange,
  });

  final CaffeineScenario simulation;
  final CaffeineTimeline timeline;
  final String bedLabel;
  final VoidCallback onClear;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      color: colors.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.caffeineCompare,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: s.caffeineExit,
                  icon: const Icon(Icons.close),
                  onPressed: onClear,
                ),
              ],
            ),
            Text(
              [
                simulation.recipe.coffee ?? simulation.recipe.method,
                _recipeDetails(simulation.recipe),
                if (simulation.percent != 100) '${simulation.percent}%',
                caffeineMg(simulation.mg),
              ].join(' · '),
            ),
            const SizedBox(height: 8),
            Text(
              '${s.caffeineBed} · $bedLabel',
              style: theme.textTheme.bodyMedium,
            ),
            Text(
              '${remainingMg(timeline, timeline.bedtime)} → ${caffeineMg(timeline.at(timeline.bedtime, simulated: true))}',
              key: const ValueKey('caffeine-comparison'),
              style: AppTheme.figures(theme.textTheme.headlineSmall),
            ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: onChange,
                icon: const Icon(Icons.swap_horiz),
                label: Text(s.caffeineChange),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

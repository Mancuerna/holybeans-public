import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_ratio.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/settle_in.dart';

/// Keep the meaning of each figure even when other fields are missing.
class BrewRecipe {
  BrewRecipe(
    this.brew,
    List<BrewMethod> methods,
    this.locale,
    Set<BrewParameter> hidden, {
    bool waterFirst = false,
  }) {
    final method = methods.where((row) => row.id == brew.methodId).firstOrNull;
    final name = method?.name ?? brew.methodName;
    espresso = isEspressoMethod(category: method?.category, methodName: name);
    final water = hidden.contains(BrewParameter.water) ? null : brew.waterGrams;
    final beverage = hidden.contains(BrewParameter.beverage)
        ? null
        : brew.beverageGrams;
    // Keep existing compact summaries water-first. History pairs the output
    // with its ratio when an espresso records both water and beverage.
    usesWater = water != null && (waterFirst || !espresso || beverage == null);
    output = usesWater ? water : beverage;
    ratio = hidden.contains(BrewParameter.ratio)
        ? null
        : formatBrewRatio(
            methodCategory: method?.category,
            methodName: name,
            doseGrams: brew.doseGrams,
            waterGrams: brew.waterGrams,
            beverageGrams: brew.beverageGrams,
            localeName: locale,
          );
  }

  final Brew brew;
  final String locale;
  late final bool espresso;
  late final bool usesWater;
  late final double? output;
  late final String? ratio;

  String? weights(double fill) {
    final values = [
      if (brew.doseGrams case final dose?) formatGrams(dose, locale),
      if (output case final grams?)
        formatGrams(settledShare(grams, fill), locale),
    ];
    return values.isEmpty ? null : values.join(' → ');
  }

  String? duration(double fill) => switch (brew.timeSeconds) {
    final seconds? => formatDuration((seconds * fill).round()),
    null => null,
  };

  List<String> parts(double fill) => [?weights(fill), ?ratio, ?duration(fill)];
}

/// The three columns have the same anchors for all cards at a given width.
class BrewCardRecipe extends StatelessWidget {
  const BrewCardRecipe({super.key, required this.recipe, required this.fill});

  final BrewRecipe recipe;
  final Animation<double> fill;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final weightLabel = [
      if (recipe.brew.doseGrams != null) s.dose,
      if (recipe.output != null) recipe.usesWater ? s.water : s.brewCardOutput,
    ].join(' → ');
    final weights = recipe.weights(1);
    final ratio = recipe.ratio;
    final duration = recipe.duration(1);
    if (weights == null && ratio == null && duration == null) {
      return const SizedBox.shrink();
    }
    final labelStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      height: 1.3,
      letterSpacing: 0,
    );
    final valueStyle = AppTheme.figures(theme.textTheme.titleMedium)
        .copyWith(height: 1.35);
    Widget figure(
      String label,
      String? value,
      CrossAxisAlignment alignment, {
      String? Function(double)? animate,
    }) {
      if (value == null) return const SizedBox.shrink();
      final text = Text(value, style: valueStyle);
      return Column(
        crossAxisAlignment: alignment,
        children: [
          Text(label, style: labelStyle),
          const SizedBox(height: 1),
          if (animate == null)
            text
          else
            AnimatedBuilder(
              animation: fill,
              child: text,
              builder: (_, child) => fill.value >= 1
                  ? child!
                  : SteadyText(
                      animate(fill.value)!,
                      settled: value,
                      style: valueStyle,
                    ),
            ),
        ],
      );
    }

    final weightFigure = figure(
      weightLabel,
      weights,
      CrossAxisAlignment.start,
      animate: recipe.weights,
    );
    final timeFigure = figure(
      s.brewCardDuration,
      duration,
      CrossAxisAlignment.end,
      animate: recipe.duration,
    );
    return Semantics(
      key: ValueKey('brew-recipe-${recipe.brew.id}'),
      label: [
        if (weights != null) '$weightLabel: $weights',
        if (ratio != null) '${s.ratio}: $ratio',
        if (duration != null) '${s.brewCardDuration}: $duration',
      ].join(', '),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: LayoutBuilder(
          builder: (context, box) {
            final narrow =
                box.maxWidth <
                265 * MediaQuery.textScalerOf(context).scale(14) / 14;
            final ratioFigure = figure(
              s.ratio,
              ratio,
              narrow ? CrossAxisAlignment.start : CrossAxisAlignment.center,
            );
            if (narrow) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 5,
                children: [
                  if (weights != null) weightFigure,
                  if (ratio != null || duration != null)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: ratioFigure),
                        Expanded(child: timeFigure),
                      ],
                    ),
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 46, child: weightFigure),
                Expanded(flex: 26, child: ratioFigure),
                Expanded(flex: 28, child: timeFigure),
              ],
            );
          },
        ),
      ),
    );
  }
}

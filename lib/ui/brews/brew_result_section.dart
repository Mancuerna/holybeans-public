import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/data/services/refractometer.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_ratio.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_section.dart';
import 'package:holybeans/ui/brews/refractometer_button.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/optional_rating_slider.dart';
import 'package:holybeans/ui/core/photo_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/equipment/recipients_page.dart';

/// "Ratio: 1:16" for what is typed, or null.
String? _ratio(BrewFormModel model) => formatBrewRatio(
  methodCategory: model.selectedMethod?.category,
  methodName: model.methodName,
  doseGrams: parseNumber(model.draft.dose.text),
  waterGrams: parseNumber(model.draft.water.text),
  beverageGrams: parseNumber(model.draft.beverage.text),
  localeName: regionalLocale.toString(),
);

/// Yield (or jug weight), TDS, ratio and EY, rating, notes and photos.
class BrewResultSection extends StatelessWidget {
  const BrewResultSection({
    super.key,
    required this.model,
    this.photos,
    this.previousYield,
    this.finalWeightKey,
  });

  final BrewFormModel model;
  final PhotoStore? photos;
  final Key? finalWeightKey;

  /// The repeated brew's yield, as a reference.
  final String? previousYield;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final draft = model.draft;
    final espresso = model.isEspresso;
    final ratio = _ratio(model);
    final ey = extractionYieldPercent(
      doseGrams: parseNumber(draft.dose.text),
      beverageGrams: parseNumber(draft.beverage.text),
      tdsPercent: draft.effectiveTds,
    );
    final beverage = model.shows(BrewParameter.beverage)
        ? numberField(
            context,
            draft.beverage,
            '${s.brewOutput} (g)',
            helperText: previousYield,
            suffix: model.jugGrams == null
                ? brewScaleFill(model, draft.beverage, 'scale-to-beverage')
                : null,
          )
        : null;
    final bypass = model.shows(BrewParameter.bypass)
        ? numberField(
            context,
            draft.bypass,
            '${s.bypassWater} (g)',
            positive: false,
          )
        : null;
    final cup = afterBypass(
      beverageGrams: parseNumber(draft.beverage.text),
      bypassGrams: bypass == null ? null : parseNumber(draft.bypass.text),
      tdsPercent: draft.effectiveTds,
    );
    final refractometer = model.devices.refractometer;
    Widget tdsField() => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          label: s.measureBrix,
          toggled: draft.brixMode,
          onTap: () => model.setBrixMode(!draft.brixMode),
          excludeSemantics: true,
          child: SwitchListTile.adaptive(
            title: Text(s.measureBrix),
            value: draft.brixMode,
            onChanged: model.setBrixMode,
          ),
        ),
        if (draft.brixMode) ...[
          numberField(context, draft.brix, s.brix, max: 100),
          const SizedBox(height: 16),
          numberField(
            context,
            draft.brixFactor,
            s.brixFactor,
            max: 1,
            validate: (v) => draft.brix.text.trim().isNotEmpty && v == null
                ? s.invalidNumber
                : null,
          ),
          const SizedBox(height: 12),
          Text(
            '${s.estimatedTds}: ${draft.effectiveTds == null ? '—' : formatDecimal(draft.effectiveTds, pattern: '0.00', locale: regionalLocale.toString())} %',
          ),
          Text(s.brixHint),
          if (bypass != null) ...[const SizedBox(height: 16), bypass],
        ] else
          FieldPair(
            numberField(
              context,
              draft.tds,
              '${cup == null ? s.tds : s.preBypassTds} (%)',
              max: 100,
              helperText: switch (model.devices.measureProblem.value) {
                R2Failed() => s.refractometerFailed,
                R2Result(:final tdsPercent) => s.refractometerBelowZero(
                  formatDecimal(
                    tdsPercent,
                    pattern: '0.00',
                    locale: regionalLocale.toString(),
                  ),
                ),
                _ => null,
              },
              // With the refractometer connected, a button measures the sample.
              suffix: refractometer != null && refractometer.connected
                  ? RefractometerButton(refractometer: refractometer)
                  : null,
            ),
            bypass,
            minimumRowWidth: refractometer?.connected == true ? 420 : 320,
          ),
      ],
    );
    final tds = !model.shows(BrewParameter.tds)
        ? bypass
        : refractometer == null
        ? tdsField()
        : ListenableBuilder(
            listenable: Listenable.merge([
              refractometer,
              model.devices.measureProblem,
            ]),
            builder: (context, _) => tdsField(),
          );
    final summary = <Widget>[
      if (cup != null && model.shows(BrewParameter.beverage))
        Text(
          '${s.inCup} ${formatDecimal(cup.grams, pattern: '0.##', locale: fieldLocale)} g',
        ),
      if (cup?.tdsPercent case final tds? when model.shows(BrewParameter.tds))
        Text(
          '${s.tds} ≈ ${formatDecimal(tds, pattern: '0.00', locale: fieldLocale)} %',
        ),
      if (ey != null && model.shows(BrewParameter.ey))
        Text(
          '${s.ey}${draft.brixMode ? ' ≈' : ''}: ${formatDecimal(ey, pattern: '0.#', locale: fieldLocale)} %',
        ),
    ];
    final measurements = <Widget>[
      if (!espresso && model.shows(BrewParameter.beverage))
        RecipientPicker(
          repository: model.repository,
          value: model.recipient?.id,
          snapshot: model.recipient,
          onChanged: model.selectRecipient,
        ),
      // Weighing the beverage in the selected recipient subtracts its tare.
      if (model.jugGrams case final jug?
          when model.shows(BrewParameter.beverage))
        KeyedSubtree(
          key: finalWeightKey,
          child: numberField(
            context,
            draft.jugTotal,
            s.weightWithJug,
            key: const ValueKey('brew-jug-total'),
            validate: (total) =>
                total != null && total <= jug ? s.recipientTooHeavy : null,
            suffix: brewScaleFill(model, draft.jugTotal, 'scale-to-jug-total'),
            helperText: s.jugTare(
              model.recipient?.name ?? s.jug,
              formatDecimal(
                jug,
                pattern: '0.#',
                locale: regionalLocale.toString(),
              ),
            ),
          ),
        ),
      if (beverage != null || tds != null)
        FieldPair(
          beverage != null && model.jugGrams == null
              ? KeyedSubtree(key: finalWeightKey, child: beverage)
              : beverage,
          tds,
          minimumRowWidth: 560,
        ),
      if (espresso && ratio != null && model.shows(BrewParameter.ratio))
        Text('${s.ratio}: $ratio'),
      if (summary.isNotEmpty)
        Wrap(spacing: 16, runSpacing: 4, children: summary),
    ];
    final tasting = <Widget>[
      if (model.shows(BrewParameter.rating))
        OptionalRatingSlider(value: model.rating, onChanged: model.setRating),
      if (model.shows(BrewParameter.notes))
        TextFormField(
          controller: draft.notes,
          textCapitalization: TextCapitalization.sentences,
          maxLines: 3,
          decoration: InputDecoration(labelText: s.notes),
        ),
      if (photos case final store? when model.shows(BrewParameter.photos))
        PhotosField(store: store, draft: model.photoDraft, label: s.brewPhoto),
    ];
    return BrewSection([
      if (measurements.isNotEmpty)
        BrewSection(measurements, title: s.resultSection),
      if (tasting.isNotEmpty) BrewSection(tasting, title: s.tasting),
    ]);
  }
}

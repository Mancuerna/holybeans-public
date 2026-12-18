import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/equipment/water_calculator_fields.dart';
import 'package:holybeans/ui/equipment/water_calculator_model.dart';
import 'package:holybeans/ui/equipment/water_choices.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:holybeans/ui/equipment/water_warning.dart';

class WaterCalculatorInputs extends StatelessWidget {
  const WaterCalculatorInputs({
    super.key,
    required this.model,
    required this.savedProfiles,
  });
  final WaterCalculatorModel model;
  final List<WaterProfile> savedProfiles;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: const ValueKey('water-mode'),
          contentPadding: EdgeInsets.zero,
          leading: Icon(modeInfo(s, model.mode).icon),
          title: Text(
            modeInfo(s, model.mode).name,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          trailing: const Icon(Icons.unfold_more),
          onTap: () async {
            final choice = await chooseWaterTask(context);
            if (context.mounted && choice != null) model.chooseMode(choice);
          },
        ),
        if (model.mode == WaterCalculationMode.preset) _presets(context, s),
        const SizedBox(height: 16),
        _heading(context, s.waterStartingSection),
        _base(s),
        const SizedBox(height: 20),
        if (model.mode == WaterCalculationMode.custom) ...[
          _target(s),
          const SizedBox(height: 20),
        ],
        _heading(context, s.waterSaltsSection),
        if (model.mode == WaterCalculationMode.quantities)
          _quantities(context, s)
        else ...[
          Text(s.waterAvailableSaltsHint),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final salt in WaterSalt.values.where(
                model.availableSalts.contains,
              ))
                InputChip(
                  key: ValueKey('water-selected-${salt.name}'),
                  label: Text(saltLabel(s, salt)),
                  deleteIcon: Icon(
                    Icons.close,
                    key: ValueKey('water-remove-${salt.name}'),
                  ),
                  onDeleted: () => model.setSalt(salt, false),
                ),
            ],
          ),
        ],
        if (model.availableSalts.length < WaterSalt.values.length)
          Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton<WaterSalt>(
              key: const ValueKey('water-add-salt'),
              tooltip: s.waterAddSalt,
              onSelected: (salt) => model.setSalt(salt, true),
              itemBuilder: (_) => [
                for (final salt in WaterSalt.values.where(
                  (s) => !model.availableSalts.contains(s),
                ))
                  PopupMenuItem(value: salt, child: Text(saltLabel(s, salt))),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  '+ ${s.waterAddSalt}',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
          ),
        if (model.availableSalts.contains(WaterSalt.calciumChloride)) ...[
          const SizedBox(height: 12),
          _calciumForm(s),
        ],
        const SizedBox(height: 24),
      ],
    );
  }

  Widget _heading(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );

  Widget _base(AppLocalizations s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            key: const ValueKey('water-distilled'),
            label: Text(s.waterDistilled),
            selected: !model.mineralWater,
            onSelected: (_) {
              model.mineralWater = false;
              model.useSavedWater = false;
              model.recalculate();
            },
          ),
          ChoiceChip(
            key: const ValueKey('water-mineral'),
            label: Text(s.waterMineralBottle),
            selected: model.mineralWater && !model.useSavedWater,
            onSelected: (_) {
              model.mineralWater = true;
              model.useSavedWater = false;
              model.recalculate();
            },
          ),
          if (savedProfiles.isNotEmpty || model.useSavedWater)
            ChoiceChip(
              key: const ValueKey('water-saved-source'),
              label: Text(s.waterSavedSource),
              selected: model.mineralWater && model.useSavedWater,
              onSelected: (_) {
                if (model.useSavedWater || savedProfiles.isEmpty) return;
                final profile =
                    savedProfiles
                        .where((p) => p.id == model.savedBaseId)
                        .firstOrNull ??
                    savedProfiles.first;
                model.useWater(profile);
              },
            ),
        ],
      ),
      const SizedBox(height: 16),
      waterInput(
        model.litres,
        s.waterFinalLitres,
        s,
        key: 'water-litres',
        positive: true,
        maximum: 10000,
      ),
      if (model.mode == WaterCalculationMode.quantities)
        SwitchListTile(
          key: const ValueKey('water-scale-doses'),
          contentPadding: EdgeInsets.zero,
          title: Text(s.waterScaleDoses),
          subtitle: Text(
            model.scaleDoses ? s.waterFixedStrength : s.waterFixedGrams,
          ),
          value: model.scaleDoses,
          onChanged: (value) {
            model.scaleDoses = value;
            model.recalculate();
          },
        ),
      if (model.mineralWater && model.useSavedWater) ...[
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: ValueKey('water-saved-base-${model.savedBaseId}'),
          initialValue: model.savedBaseId,
          isExpanded: true,
          decoration: InputDecoration(labelText: s.waterSavedBase),
          items: [
            for (final p in savedProfiles)
              DropdownMenuItem(value: p.id, child: Text(p.name)),
            if (!savedProfiles.any((p) => p.id == model.savedBaseId))
              DropdownMenuItem(
                value: model.savedBaseId,
                child: Text(model.savedBaseName ?? s.waterSavedSource),
              ),
          ],
          onChanged: (id) {
            final profile = savedProfiles.where((p) => p.id == id).firstOrNull;
            if (profile != null) model.useWater(profile);
          },
        ),
      ],
      if (model.mineralWater) ...[
        const SizedBox(height: 16),
        if (model.initialComposition case final water?)
          GhConflict(
            water,
            onResolve: (useIons) => model.resolveBaseGh(useIons: useIons),
          ),
        WaterCompositionInputs(
          key: const ValueKey('water-starting-inputs'),
          ions: model.ions,
          kh: model.baseKh,
          gh: model.baseGh,
          prefix: 'water-base',
        ),
        if (model.initialComposition?.calculatedGh != null)
          WaterDerivedValues(water: model.initialComposition!),
      ],
    ],
  );

  Widget _calciumForm(AppLocalizations s) =>
      DropdownButtonFormField<CalciumForm>(
        key: const ValueKey('water-calcium-form'),
        initialValue: model.calcium,
        isExpanded: true,
        decoration: InputDecoration(labelText: s.waterCalciumForm),
        items: [
          DropdownMenuItem(
            value: CalciumForm.anhydrous,
            child: Text(s.waterCalciumAnhydrous),
          ),
          DropdownMenuItem(
            value: CalciumForm.dihydrate,
            child: Text(s.waterCalciumDihydrate),
          ),
        ],
        onChanged: (form) {
          if (form != null) {
            model.calcium = form;
            model.recalculate();
          }
        },
      );

  Widget _quantities(BuildContext context, AppLocalizations s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(s.waterQuantitiesHelp),
      const SizedBox(height: 12),
      for (final salt in WaterSalt.values.where(model.availableSalts.contains))
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: waterInput(
            model.amounts[salt]!,
            '${saltLabel(s, salt)} (g)',
            s,
            key: 'water-amount-${salt.name}',
            helperText: saltFormula(salt, model.calcium),
            suffix: IconButton(
              key: ValueKey('water-remove-${salt.name}'),
              tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
              icon: const Icon(Icons.close),
              onPressed: () => model.setSalt(salt, false),
            ),
            maximum: 100000,
          ),
        ),
      if (model.availableSalts.isEmpty) Text(s.waterNoSalts),
    ],
  );

  Widget _target(AppLocalizations s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Wrap(
        spacing: 8,
        children: [
          ChoiceChip(
            key: const ValueKey('water-target-ions'),
            label: Text(s.waterIonTarget),
            selected: model.ionTargets,
            onSelected: (_) {
              model.ionTargets = true;
              model.recalculate();
            },
          ),
          ChoiceChip(
            key: const ValueKey('water-target-gh-mode'),
            label: Text(s.waterGhTarget),
            selected: !model.ionTargets,
            onSelected: (_) {
              model.ionTargets = false;
              model.recalculate();
            },
          ),
        ],
      ),
      const SizedBox(height: 16),
      Text(
        s.waterDesiredComposition,
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 12),
      if (model.ionTargets) ...[
        Text(s.waterTargetPriorityHint),
        const SizedBox(height: 12),
        WaterCompositionInputs(
          ions: model.targetIons,
          kh: model.targetKh,
          prefix: 'water-target',
          target: true,
        ),
      ] else
        _ghFields(s),
    ],
  );

  Widget _presets(BuildContext context, AppLocalizations s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      WaterTargetPicker(model: model, profiles: savedProfiles),
      if (model.isSavedTarget && model.savedTarget != null)
        GhConflict(
          model.savedTarget!,
          onResolve: (useIons) => model.resolveTargetGh(useIons: useIons),
        ),
      if (!model.isSavedTarget)
        if (presetHint(s, model.preset) case final hint?)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(hint, style: Theme.of(context).textTheme.bodySmall),
          ),
      if (model.missingPresetSalts.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text(
          '${s.waterMissingRecipeSalts}: ${model.missingPresetSalts.map((salt) => saltLabel(s, salt)).join(', ')}',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const ValueKey('water-use-recipe-salts'),
            onPressed: model.usePresetSalts,
            child: Text(s.waterUseRecipeSalts),
          ),
        ),
      ],
    ],
  );

  Widget _ghFields(AppLocalizations s) => Column(
    children: [
      waterInput(model.targetGh, s.waterHardness, s, key: 'water-target-gh'),
      const SizedBox(height: 12),
      waterInput(model.targetKh, s.waterAlkalinity, s, key: 'water-target-kh'),
      const SizedBox(height: 12),
      SwitchListTile(
        key: const ValueKey('water-mixture'),
        contentPadding: EdgeInsets.zero,
        title: Text(s.waterMixture),
        value: model.mixHardness,
        onChanged: (value) {
          model.mixHardness = value;
          if (value) model.availableSalts.add(WaterSalt.calciumChloride);
          if (value && model.ghSource == WaterSalt.calciumChloride) {
            model.ghSource = WaterSalt.epsom;
          }
          model.recalculate();
        },
      ),
      if (model.mixHardness) ...[
        waterInput(
          model.calciumPercent,
          s.waterCalciumPercent,
          s,
          key: 'water-calcium-percent',
          maximum: 100,
        ),
        const SizedBox(height: 8),
        Text(s.waterMixtureHint),
        const SizedBox(height: 12),
      ],
      Text(s.waterSourceHint),
      const SizedBox(height: 12),
      _source(s, true),
      const SizedBox(height: 12),
      _source(s, false),
    ],
  );

  Widget _source(AppLocalizations s, bool hardness) =>
      DropdownButtonFormField<WaterSalt>(
        key: ValueKey('water-source-$hardness-${model.mixHardness}'),
        initialValue: hardness ? model.ghSource : model.khSource,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: hardness
              ? (model.mixHardness ? s.waterMagnesiumSource : s.waterGhSource)
              : s.waterKhSource,
        ),
        items: [
          for (final salt in WaterSalt.values.where(
            (s) => hardness
                ? (model.mixHardness
                      ? s.group == WaterSaltGroup.magnesium
                      : s.isHardnessSource)
                : s.group == WaterSaltGroup.alkalinity,
          ))
            DropdownMenuItem(
              value: salt,
              child: Text(saltLabel(s, salt), overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (salt) {
          if (salt == null) return;
          if (hardness) {
            model.ghSource = salt;
            model.availableSalts.add(salt);
          } else {
            model.khSource = salt;
            model.availableSalts.add(salt);
          }
          model.recalculate();
        },
      );
}

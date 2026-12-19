import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/equipment/water_alternatives_picker.dart';
import 'package:holybeans/ui/equipment/water_calculator_inputs.dart';
import 'package:holybeans/ui/equipment/water_calculator_model.dart';
import 'package:holybeans/ui/equipment/water_calculator_result.dart';
import 'package:holybeans/ui/equipment/water_choices.dart';
import 'package:holybeans/ui/equipment/water_profile_form.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:url_launcher/url_launcher.dart';

Future<void> showWaterCalculator(
  BuildContext context,
  JournalRepository repository, {
  WaterRecipe? seed,
  WaterProfile? initialWater,
  WaterProfile? targetWater,
}) async {
  final mode = seed == null && targetWater == null
      ? await chooseWaterTask(context)
      : WaterCalculationMode.preset;
  if (mode == null || !context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) => WaterCalculatorPage(
        repository: repository,
        seed: seed,
        initialWater: initialWater,
        targetWater: targetWater,
        initialMode: mode,
      ),
    ),
  );
}

class WaterCalculatorPage extends StatefulWidget {
  const WaterCalculatorPage({
    super.key,
    required this.repository,
    this.seed,
    this.initialWater,
    this.targetWater,
    this.initialMode = WaterCalculationMode.preset,
  });
  final JournalRepository repository;
  final WaterRecipe? seed;
  final WaterProfile? initialWater;
  final WaterProfile? targetWater;
  final WaterCalculationMode initialMode;

  @override
  State<WaterCalculatorPage> createState() => _WaterCalculatorPageState();
}

class _WaterCalculatorPageState extends State<WaterCalculatorPage> {
  late final model = WaterCalculatorModel(
    seed: widget.seed,
    initialWater: widget.initialWater,
    targetWater: widget.targetWater,
    initialMode: widget.initialMode,
  );
  late Future<List<WaterProfile>> savedProfiles = widget.repository
      .watchWaterProfiles()
      .first;
  final resultKey = GlobalKey();
  final reviewing = ValueNotifier(false);
  late final scroll = ScrollController()..addListener(_updateAction);

  void _updateAction() {
    final box = resultKey.currentContext?.findRenderObject();
    if (box == null || !box.attached || !scroll.hasClients) return;
    final start = RenderAbstractViewport.of(box)
        .getOffsetToReveal(box, 0)
        .offset;
    reviewing.value =
        scroll.offset + scroll.position.viewportDimension * .45 >= start;
  }

  void _showResult() {
    FocusScope.of(context).unfocus();
    Scrollable.ensureVisible(
      resultKey.currentContext!,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOut,
    );
  }

  final formKey = GlobalKey<FormState>();

  @override
  void dispose() {
    scroll.dispose();
    reviewing.dispose();
    model.dispose();
    super.dispose();
  }

  Future<void> _link(WaterProfile profile, WaterRecipe recipe) async {
    final s = AppLocalizations.of(context);
    final old = compositionOf(profile);
    final updated = recipe.result;
    String value(double? v) => v == null ? '—' : fieldNumber(v);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(profile.name),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(s.waterLinkConfirm),
            const SizedBox(height: 12),
            Text(
              '${s.waterOriginal} → ${s.waterResult}',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            Text('${waterSummary(old)} → ${waterSummary(updated)}'),
            Text(s.waterCompositionSummary),
            for (final ion in WaterIon.values)
              Text(
                '${ionSymbol(ion)}   ${value(old[ion])} → ${value(updated[ion])}',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.waterLink),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.repository.equipment.linkWaterRecipe(profile, recipe);
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(s.waterProfileSaved)));
      Navigator.pop(context);
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) showOperationError(context, error, s.saveFailed);
    }
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    final recipe = model.recipe;
    if (recipe == null) return;
    final result = recipe.result;
    final saved = await showWaterProfileForm(
      context,
      widget.repository,
      initial: WaterProfile(
        id: '',
        name: '',
        ghPpmAsCaCO3: result.gh,
        khPpmAsCaCO3: result.kh,
        calciumPpm: result[WaterIon.calcium],
        magnesiumPpm: result[WaterIon.magnesium],
        sodiumPpm: result[WaterIon.sodium],
        potassiumPpm: result[WaterIon.potassium],
        chloridePpm: result[WaterIon.chloride],
        sulfatePpm: result[WaterIon.sulfate],
        bicarbonatePpm: result[WaterIon.bicarbonate],
        recipeJson: recipe.toJson(),
      ),
    );
    if (saved != null && mounted) {
      setState(() {
        savedProfiles = widget.repository.watchWaterProfiles().first;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).waterProfileSaved)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    // Keep the hint visible while typing, leaving room for the focused field
    // in short landscape windows where the keyboard covers the action bar.
    final liftBar = MediaQuery.sizeOf(context).height - keyboard >= 360;
    return Scaffold(
      appBar: AppBar(title: Text(s.waterCalculator)),
      body: FutureBuilder<List<WaterProfile>>(
        future: savedProfiles,
        builder: (context, snapshot) => ListenableBuilder(
          listenable: model,
          builder: (context, _) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted) _updateAction();
            });
            final recipe = model.recipe;
            final target = model.targetProfile;
            return Form(
              key: formKey,
              child: SingleChildScrollView(
                controller: scroll,
                key: const ValueKey('water-calculator-scroll'),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    WaterCalculatorInputs(
                      model: model,
                      savedProfiles: snapshot.data ?? [],
                    ),
                    const SizedBox(height: 24),
                    SizedBox(key: resultKey),
                    if (recipe != null && !model.hasConflict) ...[
                      if (model.mode == WaterCalculationMode.preset)
                        Text(
                          model.isSavedTarget
                              ? model.savedTargetName ?? s.waterSavedTarget
                              : presetLabel(s, model.preset),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      Text(
                        '${fieldNumber(recipe.litres)} L · ${recipe.baseProfileName ?? (model.mineralWater ? s.waterAnalysis : s.waterDistilled)}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      WaterAlternativesPicker(model: model),
                      WaterCalculatorResult(
                        recipe: recipe,
                        showDerived: true,
                        onLink:
                            target != null &&
                                target.recipeJson == null &&
                                target.id != recipe.baseProfileId &&
                                recipe.reachesHardnessAndAlkalinity
                            ? () => _link(target, recipe)
                            : null,
                      ),
                    ],
                    if (model.mode == WaterCalculationMode.preset &&
                        !model.isSavedTarget)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () => launchUrl(
                            Uri.parse(model.preset.source),
                            mode: LaunchMode.externalApplication,
                          ),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: Text(s.waterRecipeSource),
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            8,
            20,
            12 + (liftBar ? keyboard : 0),
          ),
          child: ListenableBuilder(
            listenable: Listenable.merge([model, reviewing]),
            builder: (context, _) {
              final ready = model.recipe != null && !model.hasConflict;
              final save = reviewing.value && ready;
              final actions = Row(
                children: [
                  if (reviewing.value)
                    IconButton(
                      tooltip: s.waterEditInputs,
                      onPressed: () => scroll.animateTo(
                        0,
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOut,
                      ),
                      icon: const Icon(Icons.arrow_upward),
                    ),
                  Expanded(
                    child: FilledButton.icon(
                      key: ValueKey(
                        save ? 'water-save-result' : 'water-view-result',
                      ),
                      onPressed: save
                          ? _save
                          : ready
                          ? _showResult
                          : null,
                      icon: Icon(save ? Icons.add : Icons.arrow_downward),
                      label: Text(
                        save
                            ? s.waterSaveResult
                            : model.mode == WaterCalculationMode.quantities
                            ? s.waterViewResult
                            : s.waterViewDoses,
                      ),
                    ),
                  ),
                ],
              );
              if (ready) return actions;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _calculationHint(s, model),
                      key: const ValueKey('water-calculation-error'),
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  actions,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

String _calculationHint(AppLocalizations s, WaterCalculatorModel model) {
  if (model.litres.text.trim().isEmpty) return s.waterMissingVolume;
  if (model.hasConflict) return s.waterResolveGh;
  if (model.missingTarget || model.missingBase || model.missingMixtureBase) {
    final water = model.missingTarget
        ? model.savedTarget!
        : model.initialComposition!;
    final needsIons = model.missingMixtureBase;
    return [
      if (model.missingTarget) s.waterMissingTarget,
      if (needsIons || water.gh == null)
        switch ((water[WaterIon.calcium], water[WaterIon.magnesium])) {
          (null, null) =>
            needsIons ? s.waterMixtureMissingBase : s.waterMissingHardness,
          (null, _) =>
            needsIons ? s.waterMissingCalcium : s.waterMissingCalciumOrGh,
          _ =>
            needsIons ? s.waterMissingMagnesium : s.waterMissingMagnesiumOrGh,
        },
      if (water.kh == null) s.waterMissingAlkalinity,
    ].join(' ');
  }
  if (model.mode == WaterCalculationMode.custom) {
    final missing = [
      if (model.targetKh.text.trim().isEmpty) 'KH',
      if (model.ionTargets)
        for (final ion in [WaterIon.calcium, WaterIon.magnesium])
          if (model.targetIons[ion]!.text.trim().isEmpty) ionSymbol(ion),
      if (!model.ionTargets && model.targetGh.text.trim().isEmpty) 'GH',
      if (!model.ionTargets &&
          model.mixHardness &&
          model.calciumPercent.text.trim().isEmpty)
        s.waterCalciumPercent,
    ];
    if (missing.isNotEmpty) return s.waterMissingGoalFields(missing.join(', '));
  }
  return s.waterInvalidCalculation;
}

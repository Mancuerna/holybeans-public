import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/water_adjustment.dart';
import 'package:holybeans/domain/water_alternatives.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';

class WaterCalculatorModel extends ChangeNotifier {
  WaterCalculatorModel({
    WaterRecipe? seed,
    WaterProfile? initialWater,
    WaterProfile? targetWater,
    WaterCalculationMode initialMode = WaterCalculationMode.preset,
  }) {
    mode = initialMode;
    if (initialMode == WaterCalculationMode.quantities && seed == null) {
      scaleDoses = false;
    }
    if (seed != null) {
      _loadRecipe(seed);
    } else if (initialWater != null) {
      _setSavedBase(initialWater);
    }
    for (final field in fields) {
      var previousText = field.text;
      field.addListener(() {
        if (field.text == previousText) return;
        previousText = field.text;
        if (_loadedNumbers[field]?.text != field.text) {
          _loadedNumbers.remove(field);
        }
        recalculate();
      });
    }
    _manualVolume = seed?.litres ?? 1;
    if (targetWater != null) {
      useTarget(targetWater);
    } else {
      recalculate();
    }
    if (seed != null) {
      final index = alternatives.indexWhere((r) => sameWaterDoses(r, seed));
      // Even if the current solver proposes different doses, open the exact
      // stored recipe and keep the other proposals available for editing.
      alternatives = [...alternatives];
      if (index < 0) {
        alternatives.add(seed);
        selectedAlternative = alternatives.length - 1;
      } else {
        alternatives[index] = seed;
        selectedAlternative = index;
      }
      recipe = seed;
    }
  }

  final litres = TextEditingController(text: '1');
  final calciumPercent = TextEditingController(text: '50');
  final targetGh = TextEditingController(text: '80');
  final targetKh = TextEditingController(text: '40');
  final baseGh = TextEditingController();
  final baseKh = TextEditingController();
  final ions = {
    for (final ion in WaterIon.values) ion: TextEditingController(),
  };
  final targetIons = {
    for (final ion in WaterIon.values)
      ion: TextEditingController(
        text: switch (ion) {
          WaterIon.calcium => '16',
          WaterIon.magnesium => '10',
          _ => '',
        },
      ),
  };
  final amounts = {
    for (final salt in WaterSalt.values) salt: TextEditingController(text: '0'),
  };
  Iterable<TextEditingController> get fields => [
    litres,
    targetGh,
    calciumPercent,
    targetKh,
    baseGh,
    baseKh,
    ...ions.values,
    ...targetIons.values,
    ...amounts.values,
  ];
  bool scaleDoses = true;
  WaterProfile? targetProfile;

  void resolveTargetGh({required bool useIons}) {
    _savedTarget = _savedTarget!.resolveGh(useIons: useIons);
    recalculate();
  }

  void resolveBaseGh({required bool useIons}) {
    _settingFields = true;
    _setBase(initialComposition!.resolveGh(useIons: useIons));
    _settingFields = false;
    recalculate();
  }

  bool get hasConflict =>
      initialComposition?.conflictingGh == true ||
      (isSavedTarget && _savedTarget?.conflictingGh == true);

  bool mineralWater = false;
  bool useSavedWater = false;
  String? savedBaseId;
  String? savedBaseName;
  bool mixHardness = false;
  bool ionTargets = true;
  bool missingMixtureBase = false;
  bool missingBase = false;
  bool missingTarget = false;
  bool isSavedTarget = false;
  String? savedTargetId;
  String? savedTargetName;

  String get targetSelection => isSavedTarget
      ? savedTargetId == null
            ? 'saved-target'
            : 'water:$savedTargetId'
      : 'preset:${preset.name}';

  bool get _savedIonTarget =>
      isSavedTarget &&
      _savedTarget?[WaterIon.calcium] != null &&
      _savedTarget?[WaterIon.magnesium] != null;

  WaterCalculationMode mode = WaterCalculationMode.preset;
  WaterPreset preset = WaterPreset.baristaHustle;
  CalciumForm calcium = CalciumForm.dihydrate;
  WaterSalt ghSource = WaterSalt.epsom;
  WaterSalt khSource = WaterSalt.sodiumBicarbonate;
  final Set<WaterSalt> availableSalts = {
    WaterSalt.epsom,
    WaterSalt.calciumChloride,
    WaterSalt.sodiumBicarbonate,
  };
  WaterRecipe? recipe;
  List<WaterRecipe> alternatives = [];
  int selectedAlternative = 0;

  void selectAlternative(int index) {
    recipe = alternatives[index];
    selectedAlternative = index;
    notifyListeners();
  }

  WaterComposition? initialComposition;
  WaterComposition? _savedTarget;
  WaterComposition? get savedTarget => _savedTarget;
  bool _settingFields = false;
  double _manualVolume = 1;

  // Keep the original value until the user edits its rounded display text.
  final _loadedNumbers =
      <TextEditingController, ({String text, double value})>{};

  void _writeNumber(TextEditingController field, double? value) {
    final text = value == null
        ? ''
        : value > 0 && value < .01
        ? fieldExact(value)
        : fieldNumber(value);
    if (value == null) {
      _loadedNumbers.remove(field);
    } else {
      _loadedNumbers[field] = (text: text, value: value);
    }
    field.text = text;
  }

  void _loadRecipe(WaterRecipe seed) {
    _writeNumber(litres, seed.litres);
    calcium = seed.calcium;
    mode = seed.mode;
    preset =
        WaterPreset.values.where((p) => p.name == seed.presetId).firstOrNull ??
        WaterPreset.baristaHustle;
    ghSource = seed.ghSource;
    khSource = seed.khSource;
    mixHardness = seed.calciumGhFraction != null;
    ionTargets = seed.ionTargets;
    availableSalts
      ..clear()
      ..addAll(
        seed.availableSalts ?? seed.grams.keys.where((s) => seed.grams[s]! > 0),
      );
    _writeNumber(calciumPercent, (seed.calciumGhFraction ?? .5) * 100);
    _writeNumber(targetGh, seed.target?.gh ?? 80);
    _writeNumber(targetKh, seed.target?.kh ?? 40);
    for (final salt in WaterSalt.values) {
      _writeNumber(amounts[salt]!, seed.grams[salt]);
    }
    if (seed.ionTargets) {
      for (final ion in WaterIon.values) {
        _writeNumber(targetIons[ion]!, seed.target?[ion]);
      }
    }
    _setBase(seed.base);
    mineralWater = switch (seed.baseSource) {
      WaterBaseSource.distilled => false,
      WaterBaseSource.saved || WaterBaseSource.manual => true,
      null =>
        seed.base.ions.values.any((v) => v == null || v != 0) ||
            seed.base.gh != 0 ||
            seed.base.kh != 0,
    };
    useSavedWater = seed.baseSource == WaterBaseSource.saved;
    savedBaseId = seed.baseProfileId;
    savedBaseName = seed.baseProfileName;
    savedTargetId = seed.targetProfileId;
    savedTargetName = seed.targetProfileName;
    _savedTarget = seed.target;
    // Reopen a current catalog formula with its original salts, even when
    // several combinations can reproduce the same ionic composition.
    if (mode == WaterCalculationMode.preset && seed.presetId == preset.name) {
      final current = preset.composition;
      final stored = seed.target;
      if (stored != null &&
          stored.gh == current.gh &&
          stored.kh == current.kh &&
          WaterIon.values.every((ion) => stored[ion] == current[ion])) {
        _savedTarget = null;
      }
    }
    isSavedTarget =
        seed.mode == WaterCalculationMode.preset && seed.presetId == null;
  }

  double? _read(TextEditingController field) {
    final text = field.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return null;
    final value = _loadedNumbers[field]?.value ?? parseNumber(text);
    if (value == null || !value.isFinite || value < 0) {
      throw const FormatException('Invalid number');
    }
    return value;
  }

  void _setBase(WaterComposition water) {
    for (final ion in WaterIon.values) {
      _writeNumber(ions[ion]!, water[ion]);
    }
    _writeNumber(baseGh, water.measuredGh);
    _writeNumber(baseKh, water.kh);
  }

  void useWater(WaterProfile profile) {
    _settingFields = true;
    _setSavedBase(profile);
    _settingFields = false;
    recalculate();
  }

  void _setSavedBase(WaterProfile profile) {
    mineralWater = true;
    useSavedWater = true;
    savedBaseId = profile.id;
    savedBaseName = profile.name;
    _setBase(compositionOf(profile));
  }

  void useTarget(WaterProfile profile) {
    mode = WaterCalculationMode.preset;
    isSavedTarget = true;
    targetProfile = profile;
    savedTargetId = profile.id;
    savedTargetName = profile.name;
    _savedTarget = compositionOf(profile);
    recalculate();
  }

  void setSalt(WaterSalt salt, bool selected) {
    _settingFields = true;
    if (selected) {
      availableSalts.add(salt);
    } else {
      availableSalts.remove(salt);
      _writeNumber(amounts[salt]!, 0);
    }
    _settingFields = false;
    recalculate();
  }

  Set<WaterSalt> get missingPresetSalts =>
      isSavedTarget ? {} : missingFor(preset);

  Set<WaterSalt> missingFor(WaterPreset reference) => reference
      .gramsPerLitre(calcium)
      .entries
      .where((e) => e.value > 0 && !availableSalts.contains(e.key))
      .map((e) => e.key)
      .toSet();

  void usePresetSalts() {
    recipe = null;
    availableSalts.addAll(missingPresetSalts);
    recalculate();
  }

  void choosePreset(WaterPreset value, {bool includeSalts = true}) {
    preset = value;
    isSavedTarget = false;
    targetProfile = null;
    savedTargetId = null;
    savedTargetName = null;
    _savedTarget = null;
    if (includeSalts) {
      usePresetSalts();
    } else {
      recalculate();
    }
  }

  void chooseMode(WaterCalculationMode value) {
    if (value == mode) return;
    if (value == WaterCalculationMode.quantities && recipe != null) {
      _settingFields = true;
      for (final salt in WaterSalt.values) {
        _writeNumber(amounts[salt]!, recipe!.grams[salt]);
      }
      _manualVolume = recipe!.litres;
      _settingFields = false;
    }
    mode = value;
    isSavedTarget = false;
    targetProfile = null;
    savedTargetId = null;
    savedTargetName = null;
    _savedTarget = null;
    recalculate();
  }

  Map<WaterSalt, double> _manualGrams(double volume) {
    final values = {
      for (final salt in availableSalts) salt: _read(amounts[salt]!) ?? 0,
    };
    if (!scaleDoses) _manualVolume = volume;
    if (volume != _manualVolume) {
      _settingFields = true;
      for (final salt in availableSalts) {
        values[salt] = values[salt]! * volume / _manualVolume;
        _writeNumber(amounts[salt]!, values[salt]);
      }
      _manualVolume = volume;
      _settingFields = false;
    }
    return values;
  }

  WaterComposition _target(double? fraction) {
    if (mode == WaterCalculationMode.preset) {
      return _savedTarget ?? preset.composition;
    }
    if (!ionTargets) {
      return customWaterTarget(
        _read(targetGh) ?? (throw const FormatException('Missing GH')),
        _read(targetKh) ?? (throw const FormatException('Missing KH')),
        ghSource,
        khSource,
        calcium,
        calciumGhFraction: fraction,
      );
    }
    final target = WaterComposition(
      ions: {for (final ion in WaterIon.values) ion: _read(targetIons[ion]!)},
      measuredKh: _read(targetKh),
    );
    if (target.gh == null || target.kh == null) {
      throw const FormatException('Missing primary targets');
    }
    return target;
  }

  Map<WaterSalt, double> _adjust(
    WaterComposition base,
    WaterComposition target,
    double volume,
    double? fraction,
  ) {
    if (mode == WaterCalculationMode.preset &&
        !mineralWater &&
        _savedTarget == null &&
        missingPresetSalts.isEmpty) {
      return preset
          .gramsPerLitre(calcium)
          .map((s, g) => MapEntry(s, g * volume));
    }
    if ((mode == WaterCalculationMode.custom && ionTargets) ||
        _savedIonTarget) {
      return adjustWaterToIons(
        base: base,
        target: target,
        litres: volume,
        calcium: calcium,
        allowed: availableSalts,
      );
    }
    if (fraction != null) {
      return adjustWaterMixture(
        base: base,
        target: target,
        litres: volume,
        calcium: calcium,
        magnesiumSource: ghSource,
        khSource: khSource,
        allowed: availableSalts,
      );
    }
    return adjustWater(
      base: base,
      target: target,
      litres: volume,
      calcium: calcium,
      allowed: mode == WaterCalculationMode.custom
          ? {ghSource, khSource}.intersection(availableSalts)
          : availableSalts,
      allowPartial: true,
    );
  }

  void recalculate() {
    if (_settingFields) return;
    final previous = selectedAlternative > 0 ? recipe : null;
    recipe = null;
    alternatives = [];
    selectedAlternative = 0;
    initialComposition = null;
    missingBase = false;
    missingTarget = false;
    missingMixtureBase = false;
    try {
      final volume = _read(litres);
      if (volume == null || volume <= 0 || volume > 10000) {
        throw const FormatException('Invalid volume');
      }
      final base = mineralWater
          ? WaterComposition(
              ions: {for (final ion in WaterIon.values) ion: _read(ions[ion]!)},
              measuredGh: _read(baseGh),
              measuredKh: _read(baseKh),
            )
          : WaterComposition.distilled();
      initialComposition = base;
      final custom = mode == WaterCalculationMode.custom;
      final fraction = custom && !ionTargets && mixHardness
          ? (_read(calciumPercent) ??
                    (throw const FormatException('Missing split'))) /
                100
          : null;
      if (isSavedTarget &&
          (_savedTarget?.gh == null || _savedTarget?.kh == null)) {
        missingTarget = true;
      } else if (((custom && (ionTargets || fraction != null)) ||
              _savedIonTarget) &&
          (base[WaterIon.calcium] == null ||
              base[WaterIon.magnesium] == null)) {
        missingMixtureBase = true;
      } else if (mode != WaterCalculationMode.quantities &&
          (base.gh == null || base.kh == null)) {
        missingBase = true;
      } else {
        final target = mode == WaterCalculationMode.quantities
            ? null
            : _target(fraction);
        final grams = target == null
            ? _manualGrams(volume)
            : _adjust(base, target, volume, fraction);
        recipe = WaterRecipe(
          litres: volume,
          calcium: calcium,
          mode: mode,
          base: base,
          grams: grams,
          baseSource: !mineralWater
              ? WaterBaseSource.distilled
              : useSavedWater
              ? WaterBaseSource.saved
              : WaterBaseSource.manual,
          baseProfileId: useSavedWater && mineralWater ? savedBaseId : null,
          baseProfileName: useSavedWater && mineralWater ? savedBaseName : null,
          targetProfileId: isSavedTarget ? savedTargetId : null,
          targetProfileName: isSavedTarget ? savedTargetName : null,
          target: target,
          presetId: mode == WaterCalculationMode.preset && !isSavedTarget
              ? preset.name
              : null,
          ghSource: ghSource,
          khSource: khSource,
          calciumGhFraction: fraction,
          ionTargets: custom && ionTargets,
          availableSalts: availableSalts,
        );
        alternatives = waterAlternatives(recipe!);
        if (previous != null) {
          final index = alternatives.indexWhere(
            (r) => sameWaterDoses(r, previous),
          );
          if (index >= 0) {
            selectedAlternative = index;
            recipe = alternatives[index];
          }
        }
      }
    } on FormatException {
      recipe = null;
    } on ArgumentError {
      recipe = null;
    }
    notifyListeners();
  }

  @override
  void dispose() {
    for (final field in fields) {
      field.dispose();
    }
    super.dispose();
  }
}

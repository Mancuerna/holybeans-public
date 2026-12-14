import 'dart:convert';

import 'package:holybeans/ui/brews/brew_draft.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';

typedef _BrewEdit = ({String fields, BrewReading reading, BrewProfile profile});

class BrewFormChanges {
  BrewFormChanges(this.model) : _initial = _snapshot(model);

  final BrewFormModel model;
  final _BrewEdit _initial;

  bool get changed =>
      model.timer.running ||
      model.devices.curve != null ||
      model.alignedPortal != null ||
      model.importedShot != null ||
      model.importedGaggimateShot != null ||
      model.importedFreePour != null ||
      _snapshot(model) != _initial;

  static _BrewEdit _snapshot(BrewFormModel model) => (
    reading: model.draft.reading,
    profile: model.draft.profileSnapshot,
    // Preserve incomplete input too, even when it cannot yet be parsed.
    fields: jsonEncode([
      for (final field in model.draft.fields) field.text,
      model.coffeeId,
      model.lotId,
      if (model.doseSourceCorrection case final source?) [source.portionId],
      model.methodId,
      model.selectedPreset?.preset.id,
      model.grinderId,
      model.isPreGround,
      model.waterProfileId,
      model.recipient?.id,
      model.recipient?.name,
      model.recipient?.emptyGrams,
      model.recipient?.isPortafilter,
      model.selectedToolIds.toList()..sort(),
      model.brewedAt.toIso8601String(),
      model.rating,
      model.draft.consumedPercent,
      model.photoDraft.current,
      model.draft.pours.editState,
    ]),
  );
}

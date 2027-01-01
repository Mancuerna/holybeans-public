import 'package:flutter/widgets.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/meticulous_client.dart';
import 'package:holybeans/data/services/meticulous_free_pour.dart';
import 'package:holybeans/domain/brew_input.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/domain/gaggimate/shot.dart';
import 'package:holybeans/domain/recipient_snapshot.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/ui/brews/brew_draft.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/photos_draft.dart';

/// Equipment captured before the frozen portion picker can suspend a save.
class BrewEquipment {
  const BrewEquipment({
    required this.method,
    required this.espresso,
    required this.presetId,
    required this.grinder,
    required this.previousGrinderName,
    required this.isPreGround,
    required this.waterProfileId,
    required this.recipient,
    required this.toolIds,
  });
  final BrewMethod method;
  final bool espresso;
  final String? presetId;
  final Grinder? grinder;
  final String? previousGrinderName;
  final bool isPreGround;
  final String? waterProfileId;
  final Recipient? recipient;
  final List<String> toolIds;

  String? get grinderName =>
      isPreGround ? null : grinder?.name ?? previousGrinderName;

  RecipientSnapshot? get snapshot {
    final value = recipient;
    return value == null
        ? null
        : RecipientSnapshot(
            id: value.id,
            name: value.name,
            grams: value.emptyGrams,
            isPortafilter: value.isPortafilter,
          );
  }
}

/// Maps a form snapshot to one repository save, then cleans unused photos.
class BrewFormPersistence {
  BrewFormPersistence(this.repository, this.draft, this.photoDraft);

  final JournalRepository repository;
  final BrewDraft draft;
  final PhotosDraft photoDraft;

  Future<BrewSaveOutcome> save({
    String? id,
    required String coffeeId,
    String? lotId,
    FrozenBrewSource? frozenSource,
    BrewDoseSource? doseSourceCorrection,
    required BrewEquipment equipment,
    double? rating,
    required DateTime brewedAt,
    MeticulousShot? shot,
    GaggimateShot? gaggimateShot,
    MeticulousFreePour? freePour,
    ShotCurve? curve,
  }) async {
    final espresso = equipment.espresso;
    final grinder = equipment.grinder;
    final isPreGround = equipment.isPreGround;
    int? integer(TextEditingController field) =>
        int.tryParse(field.text.trim());
    final hasCurve =
        curve != null ||
        freePour?.curve != null ||
        !espresso &&
            draft.pours.waterPlanUsed &&
            id != null &&
            await repository.brewCurve(id) != null;
    final pours = espresso
        ? BrewPours()
        : draft.pours.valueForSave(
            dose: parseNumber(draft.dose.text),
            water: parseNumber(draft.water.text),
            hasCurve: hasCurve,
          );
    final reading = draft.reading;
    final bypass = parseNumber(draft.bypass.text);
    final profile = draft.profileSnapshot;
    final outcome = await repository.saveBrewWithOutcome(
      BrewInput(
        coffeeId: coffeeId,
        lotId: lotId,
        frozenSource: frozenSource,
        doseSourceCorrection: doseSourceCorrection,
        methodId: equipment.method.id,
        equipmentPresetId: equipment.presetId,
        methodName: equipment.method.name,
        grinderId: grinder?.id,
        grinderName: equipment.grinderName,
        waterProfileId: equipment.waterProfileId,
        recipient: equipment.snapshot,
        replaceRecipient: true,
        isPreGround: isPreGround,
        grindSetting: isPreGround ? null : draft.grindSetting.text,
        methodToolIds: equipment.toolIds,
        doseGrams: parseNumber(draft.dose.text),
        waterGrams: espresso ? null : parseNumber(draft.water.text),
        temperatureC: parseNumber(draft.temperature.text),
        beverageGrams: parseNumber(draft.beverage.text),
        timeSeconds: draft.timeSeconds,
        tdsPercent: reading.tdsPercent,
        bypassGrams: bypass == 0 ? null : bypass,
        brix: reading.brix,
        brixFactor: reading.brixFactor,
        feederRpm: !isPreGround && grinder?.hasAdjustableFeederRpm == true
            ? integer(draft.feederRpm)
            : null,
        grindRpm: !isPreGround && grinder?.hasAdjustableRpm == true
            ? integer(draft.grindRpm)
            : null,
        pressureBar: espresso ? parseNumber(draft.pressure.text) : null,
        preinfusionSeconds: espresso ? integer(draft.preinfusion) : null,
        bloomSeconds: espresso || draft.pours.bloomCount == 0
            ? null
            : integer(draft.bloom),
        pours: pours,
        firstDripSeconds: espresso ? integer(draft.firstDrip) : null,
        rating: rating,
        consumedPercent: draft.consumedPercent,
        notes: draft.notes.text,
        profileName: profile.name,
        extractionProfileJson: espresso ? profile.json : null,
        replaceExtractionProfile: true,
        brewedAt: brewedAt,
      ),
      id: id,
      shot: espresso ? shot : null,
      gaggimateShot: espresso ? gaggimateShot : null,
      freePour: espresso ? null : freePour,
      curve: curve,
      photos: photoDraft.changed ? photoDraft.current : null,
    );
    await photoDraft.commit();
    return outcome;
  }
}

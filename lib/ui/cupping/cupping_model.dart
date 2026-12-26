import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/device_feedback.dart';
import 'package:holybeans/domain/cupping.dart';

/// Owns the recoverable draft and serialises writes before finalisation.
class CuppingModel extends ChangeNotifier {
  CuppingModel(
    this.repository,
    this.session,
    this.draft, {
    int Function()? clock,
  }) : clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (!completed) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => tick());
    }
    _wake();
  }

  final JournalRepository repository;
  CuppingSession session;
  final CuppingDraft draft;
  final int Function() clock;
  final feedback = const DeviceFeedback();
  List<Coffee> coffees = [];
  List<CoffeeLot> lots = [];
  List<FrozenPortion> portions = [];
  List<Grinder> grinders = [];
  List<WaterProfile> waters = [];
  final missingCups = <int>{};
  Timer? _timer;
  Timer? _autosave;
  Future<void> _writes = Future.value();
  bool _disposed = false;
  bool _awake = false;
  bool busy = false;
  Object? error;
  int selected = 0;
  bool matrix = false;
  bool reviewingBlindScores = false;
  bool get completed => session.completedAtMs != null;
  late final elapsedSeconds = ValueNotifier<int>(elapsed);
  bool editingScores = false;
  final _scoreEdits = <CuppingScorePosition, double?>{};
  bool get hasScoreEdits => _scoreEdits.isNotEmpty;

  int get elapsed => draft.elapsedAt(clock());
  bool get canStart =>
      draft.phase == CuppingPhase.setup &&
      draft.recipeValid &&
      (draft.blind || assignmentsValid);
  bool get scoresLocked => completed || (draft.blind && draft.revealed);
  bool get clockPaused => draft.pausedAtMs != null;
  bool get canFinish => draft.ready && assignmentsValid;
  bool repairingAssignments = false;

  bool get assignmentsValid => draft.cups.every((cup) {
    if (!coffees.any((c) => c.id == cup.coffeeId && c.archivedAtMs == null)) {
      return false;
    }
    final active = lots.where(
      (lot) => lot.coffeeId == cup.coffeeId && lot.archivedAtMs == null,
    );
    if (cup.lotId == null) return active.isEmpty && cup.frozenPortionId == null;
    return active.any((lot) => lot.id == cup.lotId) &&
        (cup.frozenPortionId == null ||
            portions.any(
              (p) =>
                  p.id == cup.frozenPortionId &&
                  p.lotId == cup.lotId &&
                  p.remainingGrams > 0,
            ));
  });

  void resumeScoring() {
    repairingAssignments = false;
    _notify();
  }

  void setBlind(bool value) {
    if (draft.phase != CuppingPhase.setup) return;
    change(() {
      draft.blind = value;
      draft.revealed = false;
      for (final cup in draft.cups) {
        cup.coffeeId = null;
        cup.lotId = null;
        cup.frozenPortionId = null;
      }
    });
  }

  Future<bool> reveal() async {
    if (!draft.canReveal || busy || completed) return false;
    busy = true;
    _notify();
    try {
      await loadCatalogs();
      draft.revealed = true;
      draft.phase = CuppingPhase.review;
      if (!await flush()) {
        draft.revealed = false;
        draft.phase = CuppingPhase.tasting;
        return false;
      }
      return true;
    } catch (e, stack) {
      reportError(e, stack);
      error = e;
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  void reviewBlindScores(bool value) {
    reviewingBlindScores = value;
    _notify();
  }

  Future<void> loadCatalogs() async {
    final catalog = await repository.cuppingCatalog();
    coffees = catalog.coffees..sort((a, b) => a.name.compareTo(b.name));
    lots = catalog.lots;
    portions = catalog.portions;
    repairingAssignments =
        !completed &&
        !draft.blind &&
        draft.startedAtMs != null &&
        !assignmentsValid;
    grinders = catalog.grinders..sort((a, b) => a.name.compareTo(b.name));
    waters = catalog.waters..sort((a, b) => a.name.compareTo(b.name));
    if (completed) {
      final links = await repository.cuppingCups(session.id);
      for (var i = 0; i < draft.cups.length; i++) {
        final link = links.where((c) => c.position == i).firstOrNull;
        final brew = link == null ? null : await repository.brew(link.brewId);
        if (brew == null) {
          missingCups.add(i);
          continue;
        }
        final cup = draft.cups[i];
        cup.coffeeId = brew.coffeeId;
        cup.commonGrinder = false;
        cup.grinderId = brew.grinderId;
        cup.grindSetting = brew.grindSetting ?? '';
        cup.commonWater = false;
        cup.waterProfileId = brew.waterProfileId;
        cup.rating = brew.rating;
        cup.scores = [
          brew.acidity,
          brew.sweetness,
          brew.bitterness,
          brew.body,
          brew.aftertaste,
        ];
        if (brew.rating != null) cup.notEvaluated[0] = false;
        for (var score = 0; score < 5; score++) {
          if (cup.scores[score] != null) cup.notEvaluated[score + 1] = false;
        }
        cup.notes = brew.notes ?? '';
      }
    }
    _notify();
  }

  void change(void Function() edit) {
    if (completed || busy) return;
    edit();
    error = null;
    _autosave?.cancel();
    _autosave = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(flush()),
    );
    _notify();
  }

  void editSavedScores(bool editing) {
    if (!completed || busy) return;
    editingScores = editing;
    _scoreEdits.clear();
    error = null;
    _notify();
  }

  double? scoreValue(int cup, int slot) {
    final position = (cup: cup, slot: slot);
    if (_scoreEdits.containsKey(position)) return _scoreEdits[position] ?? -1;
    final row = draft.cups[cup];
    if (row.notEvaluated[slot]) return -1;
    return slot == 0 ? row.rating : row.scores[slot - 1]?.toDouble();
  }

  void changeScore(int cup, int slot, double? selection) {
    final skipped = selection == -1;
    final value = skipped ? null : selection;
    if (completed) {
      if (!editingScores ||
          busy ||
          missingCups.contains(cup) ||
          selection == null) {
        return;
      }
      _scoreEdits[(cup: cup, slot: slot)] = value;
      _notify();
    } else if (!scoresLocked) {
      change(() => draft.cups[cup].setScore(slot, value, skipped: skipped));
    }
  }

  Future<void> saveScores() async {
    if (!editingScores || busy || !hasScoreEdits) return;
    busy = true;
    _notify();
    try {
      await repository.updateCuppingScores(session.id, _scoreEdits);
      for (final entry in _scoreEdits.entries) {
        final (:cup, :slot) = entry.key;
        draft.cups[cup].setScore(
          slot,
          entry.value,
          skipped: entry.value == null,
        );
      }
      _scoreEdits.clear();
      editingScores = false;
      error = null;
    } catch (e, stack) {
      reportError(e, stack);
      error = e;
    } finally {
      busy = false;
      _notify();
    }
  }

  void select(int index) {
    selected = index;
    _notify();
  }

  void toggleView() {
    matrix = !matrix;
    _notify();
  }

  /// The clock continues from a timestamp across navigation and app restarts.
  void tick() {
    if (_disposed || completed || clockPaused) return;
    elapsedSeconds.value = elapsed;
    // Only infusion and cooling have countdowns and trigger alerts.
    if (draft.phase != CuppingPhase.infusion &&
        draft.phase != CuppingPhase.cooling) {
      return;
    }
    if (draft.phase == CuppingPhase.infusion &&
        elapsed >= draft.crustSeconds &&
        !draft.crustAlerted) {
      change(() => draft.crustAlerted = true);
      if (draft.sound) unawaited(feedback.play(BrewSound.crust));
    } else if (draft.phase == CuppingPhase.cooling &&
        elapsed >= draft.tastingSeconds &&
        !draft.tastingAlerted) {
      change(() => draft.tastingAlerted = true);
      if (draft.sound) unawaited(feedback.play(BrewSound.tasting));
    }
    _notify();
  }

  Future<bool> start() async {
    if (!canStart || busy) return false;
    busy = true;
    _notify();
    try {
      await repository.validateCuppingSetup(draft);
      draft.startedAtMs = clock();
      draft.timerStartedAtMs = draft.startedAtMs;
      draft.phase = CuppingPhase.infusion;
      if (!await flush()) {
        draft.startedAtMs = null;
        draft.timerStartedAtMs = null;
        draft.phase = CuppingPhase.setup;
        return false;
      }
      _wake();
      return true;
    } catch (e, stack) {
      reportError(e, stack);
      error = e;
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  void chooseCoffee(CuppingCupDraft cup, String? id) {
    if (draft.blind && !draft.revealed) return;
    change(() {
      cup.coffeeId = id;
      cup.lotId = null;
      cup.frozenPortionId = null;
      final active = lots
          .where((l) => l.coffeeId == id && l.archivedAtMs == null)
          .toList();
      if (active.length > 1 && active.any((l) => l.separatePurchase == true)) {
        return;
      }
      final fresh = active
          .where(
            (l) =>
                l.remainingGrams == null ||
                l.remainingGrams! - (l.overdrawGrams ?? 0) + 0.000001 >=
                    draft.dose,
          )
          .firstOrNull;
      if (fresh != null) {
        cup.lotId = fresh.id;
        return;
      }
      final frozen = portions
          .where(
            (p) =>
                active.any((l) => l.id == p.lotId) &&
                p.remainingGrams + 0.000001 >= draft.dose,
          )
          .firstOrNull;
      cup.lotId = frozen?.lotId ?? active.firstOrNull?.id;
      cup.frozenPortionId = frozen?.id;
    });
  }

  void breakCrust() => change(() {
    draft.brokenAtMs = clock();
    draft.phase = CuppingPhase.cooling;
  });
  void taste() => change(() {
    draft.tastingAtMs = clock();
    draft.phase = CuppingPhase.tasting;
  });

  void toggleClock() => change(() {
    if (draft.pausedAtMs case final paused?) {
      draft.pausedTotalMs += (clock() - paused).clamp(0, 1 << 30);
      draft.pausedAtMs = null;
    } else {
      draft.pausedAtMs = clock();
    }
  });

  void resetClock() => change(() {
    final now = clock();
    final base = draft.phase == CuppingPhase.cooling ? draft.crustSeconds : 0;
    draft.timerStartedAtMs = now - base * 1000;
    draft.pausedAtMs = null;
    draft.pausedTotalMs = 0;
    if (draft.phase == CuppingPhase.infusion) draft.crustAlerted = false;
    if (draft.phase == CuppingPhase.cooling) draft.tastingAlerted = false;
  });

  void setTarget({required bool infusion, required int seconds}) => change(() {
    if (infusion) {
      draft.crustSeconds = seconds;
    } else {
      draft.tastingSeconds = seconds;
    }
    draft.crustAlerted = false;
    draft.tastingAlerted = false;
  });

  Future<bool> flush() async {
    _autosave?.cancel();
    if (completed) return true;
    final snapshot = CuppingDraft.fromJson(draft.toJson());
    var success = true;
    _writes = _writes.then((_) async {
      try {
        await repository.saveCuppingDraft(session.id, snapshot);
        error = null;
      } catch (e, stack) {
        reportError(e, stack);
        error = e;
        success = false;
      }
    });
    await _writes;
    _notify();
    return success;
  }

  Future<bool> finish() async {
    if (busy || completed || !canFinish) return false;
    busy = true;
    _notify();
    try {
      if (!await flush()) return false;
      await repository.finishCupping(session.id, draft);
      session = (await repository.cuppingSession(session.id))!;
      _timer?.cancel();
      if (_awake) {
        _awake = false;
        unawaited(feedback.keepScreenOn(false));
      }
      return true;
    } catch (e, stack) {
      reportError(e, stack);
      error = e;
      return false;
    } finally {
      busy = false;
      _notify();
    }
  }

  void _wake() {
    if (!completed && draft.phase != CuppingPhase.setup && !_awake) {
      _awake = true;
      unawaited(feedback.keepScreenOn(true));
    }
  }

  void _notify() {
    if (_disposed) return;
    if (!completed) elapsedSeconds.value = elapsed;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _autosave?.cancel();
    _disposed = true;
    elapsedSeconds.dispose();
    if (_awake) unawaited(feedback.keepScreenOn(false));
    super.dispose();
  }
}

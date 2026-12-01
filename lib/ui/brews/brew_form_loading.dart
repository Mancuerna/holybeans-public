part of 'brew_form_model.dart';

/// Starts and retries the form-owned catalogs and dependent selections.
extension BrewFormLoading on BrewFormModel {
  void _start({
    String? initialCoffeeId,
    String? initialLotId,
    String? initialMethodId,
  }) {
    _aimAt(existing ?? seed);
    _repeatedRecipientId = existing == null && repeat
        ? seed?.recipientId
        : null;
    _recipientChosen = existing != null || _repeatedRecipientId != null;
    recipient = historicalRecipient;
    if (recipient != null && !recipient!.isPortafilter) {
      draft.fillJugTotal(recipient!.emptyGrams);
    }
    methodId = existing?.methodId ?? initialMethodId ?? seed?.methodId;
    waterProfileId =
        existing?.waterProfileId ?? (repeat ? seed?.waterProfileId : null);
    isPreGround = existing?.isPreGround ?? seed?.isPreGround ?? false;
    grinderId = isPreGround ? null : existing?.grinderId ?? seed?.grinderId;
    if (selectedPreset case final details?) {
      _applyPresetEquipment(details);
    }
    final preferred = existing?.coffeeId ?? initialCoffeeId ?? seed?.coffeeId;
    coffeeId = coffees.any((coffee) => coffee.id == preferred)
        ? preferred
        : repeat
        ? null
        : coffees.firstOrNull?.id;
    catalogs.prepareLots(loading: coffeeId != null);

    _watchPresets();
    _subscriptions.add(
      settings.watchHidden().listen((hidden) {
        hiddenFields = hidden;
        _notify();
      }),
    );
    draft.jugTotal.addListener(() => draft.applyTare(jugGrams));

    if (_fresh && methodId != null) {
      unawaited(_applyMethodMemory(methodId!));
    }
    if (isNew) unawaited(_loadDialIn());
    unawaited(_loadSavedTools());
    _watchCatalogs();
    unawaited(_loadProfileSuggestions());
    if (coffeeId != null) {
      _loadLots(
        coffeeId!,
        preferred: existing?.lotId ?? initialLotId ?? seed?.lotId,
      );
    }
  }

  Future<void> _loadProfileSuggestions() => catalogs.loadProfileSuggestions();
  Future<void> _loadSavedTools() => toolSelection.loadSaved();
  Future<void> _loadLots(String id, {String? preferred}) =>
      catalogs.loadLots(id, preferred: preferred);
  Future<void> _loadTools(
    String id, {
    Iterable<String> preferredIds = const [],
  }) => toolSelection.load(id, preferredIds: preferredIds);
  Future<void> retryLoads() async {
    if (_retrying || _disposed) return;
    _retrying = true;
    _notify();
    try {
      await catalogs.restart();
      if (_disposed) return;
      if (!savedToolsLoaded) await _loadSavedTools();
      if (_disposed) return;
      if (coffeeId case final coffee? when catalogs.lotsFailed) {
        catalogs.prepareLots();
        await _loadLots(
          coffee,
          preferred: lotId ?? existing?.lotId ?? seed?.lotId,
        );
      }
      if (_disposed) return;
      if (methodId case final method?) {
        await _loadTools(method, preferredIds: selectedToolIds.toList());
      }
    } finally {
      _retrying = false;
      _notify();
    }
  }
}

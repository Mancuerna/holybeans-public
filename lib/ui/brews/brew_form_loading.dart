part of 'brew_form_model.dart';

/// Starts and retries the form-owned catalogs and dependent selections.
extension BrewFormLoading on BrewFormModel {
  void _start({
    String? initialCoffeeId,
    String? initialLotId,
    String? initialMethodId,
  }) {
    _aimAt(existing ?? _seedFor(BrewParameter.ratio));
    _repeatedRecipientId = existing == null && repeat
        ? _seedFor(BrewParameter.recipient)?.recipientId
        : null;
    _recipientChosen =
        existing != null ||
        _repeatedRecipientId != null ||
        (repeat && !repeatFields.contains(BrewParameter.recipient));
    recipient = historicalRecipient;
    if (recipient != null && !recipient!.isPortafilter) {
      draft.fillJugTotal(recipient!.emptyGrams);
    }
    methodId =
        existing?.methodId ??
        initialMethodId ??
        _seedFor(BrewParameter.method)?.methodId;
    waterProfileId =
        existing?.waterProfileId ??
        (repeat ? _seedFor(BrewParameter.waterProfile)?.waterProfileId : null);
    isPreGround =
        existing?.isPreGround ??
        _seedFor(BrewParameter.grinder)?.isPreGround ??
        false;
    grinderId = isPreGround
        ? null
        : existing?.grinderId ?? _seedFor(BrewParameter.grinder)?.grinderId;
    if (selectedPreset case final details?) {
      _applyPresetEquipment(details);
    }
    final preferred =
        existing?.coffeeId ??
        initialCoffeeId ??
        _seedFor(BrewParameter.coffee)?.coffeeId;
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
        preferred:
            existing?.lotId ??
            initialLotId ??
            _seedFor(BrewParameter.coffee)?.lotId,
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
          preferred:
              lotId ?? existing?.lotId ?? _seedFor(BrewParameter.coffee)?.lotId,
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

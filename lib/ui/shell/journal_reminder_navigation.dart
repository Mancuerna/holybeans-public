part of 'journal_shell.dart';

extension _ReminderNavigation on _JournalShellState {
  void _startReminders() {
    services.openRate?.addListener(_openRateFromReminder);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _openRateFromReminder(),
    );
    if (services.reminders case final YearReviewReminders reminders) {
      _yearReviewSync = YearReviewReminderSync(reminders, journal);
    }
    if (services.reminders case final FreezeReminders reminders) {
      _freezeSync = FreezeReminderSync(
        reminders,
        repository.coffees.watchFreezeReminders(),
        repository.coffees.muteFreezeReminder,
      );
    }
  }

  void _relabelReminders(AppLocalizations labels) {
    _yearReviewSync?.relabel(labels);
    _freezeSync?.relabel(labels);
  }

  void _stopReminders() {
    _yearReviewSync?.dispose();
    _freezeSync?.dispose();
    services.openRate?.removeListener(_openRateFromReminder);
  }

  /// Opens the sheet identified by the tapped notification.
  Future<void> _openRateFromReminder() async {
    final brewId = services.openRate?.value;
    if (brewId == null || !mounted) return;
    services.openRate!.value = null;
    if (yearFromReviewPayload(brewId) case final year?) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BrewRowsLoader(
            load: repository.reads.analytics,
            builder: (brews) => ListenableBuilder(
              listenable: journal,
              builder: (context, _) {
                if (journal.hasError) {
                  return Scaffold(
                    appBar: AppBar(),
                    body: Center(
                      child: Text(AppLocalizations.of(context).dataError),
                    ),
                  );
                }
                if (journal.loading) {
                  return const Scaffold(
                    body: Center(child: CircularProgressIndicator()),
                  );
                }
                return YearReviewPage(
                  initialYear: year,
                  brews: brews,
                  lots: journal.lots,
                  components: journal.data.components,
                  methods: methods,
                  coffees: journal.coffees,
                  photos: photos,
                  photoOf: (brew) async =>
                      (await queries.brewPhotos(brew.id)).firstOrNull ??
                      (await queries.coffeePhotos(brew.coffeeId)).firstOrNull,
                );
              },
            ),
          ),
        ),
      );
      return;
    }
    if (parseFreezePayload(brewId) case final target?) {
      final coffee = await repository.coffee(target.coffee);
      if (coffee == null || coffee.archivedAtMs != null || !mounted) return;
      final lots = await repository.coffeeLots(coffee.id);
      if (!mounted) return;
      final lot = lots
          .where((l) => l.id == target.lot && l.archivedAtMs == null)
          .firstOrNull;
      if (lot == null) return;
      final due = freezeReminderDate(
        DateTime.tryParse(lot.roastDate ?? ''),
        coffee.restDays,
        pauseDays: lot.frozenPauseDays ?? 0,
      );
      if (lot.freezeReminder == true &&
          due?.millisecondsSinceEpoch == target.due &&
          (unfrozenGrams(lot) ?? 0) > 0) {
        await showFreezeSheet(context, freezer, lots: [lot]);
      } else {
        showCoffeeDetails(coffee, journal.data);
      }
      return;
    }
    final brew = await repository.brew(brewId);
    if (brew == null || !mounted) return;
    final coffee = await repository.coffee(brew.coffeeId);
    if (!mounted) return;
    await rateBrew(brew, coffee);
  }
}

import 'package:flutter/widgets.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/services/year_review_reminders.dart';
import 'package:holybeans/domain/coffee_year.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/shell/journal_view_model.dart';
import 'package:holybeans/ui/year_review/year_review_data.dart';

/// Keeps one local December alarm for a year with journal entries.
class YearReviewReminderSync {
  YearReviewReminderSync(this.service, this.journal) {
    journal.addListener(refresh);
    lifecycle = AppLifecycleListener(onResume: refresh);
  }

  final YearReviewReminders service;
  final JournalViewModel journal;
  late final AppLifecycleListener lifecycle;
  AppLocalizations? labels;
  YearReviewNotice? desired;
  bool initialized = false;
  Future<void> pending = Future.value();
  bool disposed = false;

  void relabel(AppLocalizations value) {
    labels = value;
    refresh();
  }

  void refresh() {
    final s = labels;
    if (journal.loading || journal.hasError || s == null) return;
    final now = DateTime.now();
    final dates = [
      ...?journal.data.overview?.yearDates,
      ...yearJournalDates(const [], journal.lots),
    ];
    final hasEntries = coffeeYears(dates, now).contains(now.year);
    final next = hasEntries
        ? (
            due: yearReviewReminderDate(now.year),
            title: s.yearReviewTitle,
            body: s.yearReviewSeason(now.year),
          )
        : null;
    if (initialized && next == desired) return;
    initialized = true;
    desired = next;
    pending = pending.then((_) async {
      if (disposed || next != desired) return;
      try {
        await service.updateYearReview(next);
      } catch (error, stack) {
        initialized = false;
        reportError(error, stack);
      }
    });
  }

  void dispose() {
    disposed = true;
    lifecycle.dispose();
    journal.removeListener(refresh);
  }
}

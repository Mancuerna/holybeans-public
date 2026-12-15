import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/domain/freeze_reminder.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';

/// Serializes Android alarm updates while stock, locale or local time changes.
class FreezeReminderSync {
  FreezeReminderSync(
    this.service,
    Stream<List<(Coffee, CoffeeLot)>> rows,
    this.onMute,
  ) {
    _subscription = rows.listen((value) {
      _rows = value;
      _refresh();
    }, onError: reportError);
    _lifecycle = AppLifecycleListener(onResume: _refresh);
  }
  final FreezeReminders service;
  final Future<void> Function(FreezeTarget) onMute;
  late final StreamSubscription<List<(Coffee, CoffeeLot)>> _subscription;
  late final AppLifecycleListener _lifecycle;
  List<(Coffee, CoffeeLot)>? _rows;
  AppLocalizations? _labels;
  bool _dirty = false;
  bool _busy = false;
  bool _disposed = false;

  void relabel(AppLocalizations labels) {
    _labels = labels;
    _refresh();
  }

  Future<void> _refresh() async {
    _dirty = true;
    if (_busy) return;
    _busy = true;
    try {
      while (_dirty && !_disposed) {
        _dirty = false;
        final labels = _labels;
        final rows = _rows;
        if (labels == null || rows == null) return;
        final notices = <FreezeNotice>[];
        for (final (coffee, lot) in rows) {
          final date = freezeReminderDate(
            DateTime.tryParse(lot.roastDate ?? ''),
            coffee.restDays,
            pauseDays: lot.frozenPauseDays ?? 0,
          );
          if (date != null) {
            notices.add((
              target: (
                coffee: coffee.id,
                lot: lot.id,
                due: date.millisecondsSinceEpoch,
              ),
              title: labels.freezeCoffee,
              stop: labels.freezeStop,
              body: labels.freezeReminderBody(
                coffee.name,
                bagLabel(lot, labels),
              ),
            ));
          }
        }
        try {
          final muted = await service.reconcileFreeze(notices);
          for (final target in muted) {
            if (_disposed) return;
            await onMute(target);
          }
        } catch (error, stack) {
          reportError(error, stack);
        }
      }
    } finally {
      _busy = false;
    }
  }

  void dispose() {
    _disposed = true;
    _lifecycle.dispose();
    unawaited(_subscription.cancel());
  }
}

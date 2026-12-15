import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/domain/freeze_reminder.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

class FreezeReminderField extends StatelessWidget {
  const FreezeReminderField({
    super.key,
    required this.roast,
    required this.days,
    required this.enabled,
    required this.onChanged,
    this.pauseDays = 0,
  });
  final DateTime? roast;
  final int? days;
  final int pauseDays;
  final bool enabled;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) {
    final date = freezeReminderDate(roast, days, pauseDays: pauseDays);
    if (date == null) return const SizedBox.shrink();
    final s = AppLocalizations.of(context);
    final due = !date.isAfter(DateTime.now());
    if (due && !enabled) return Text(s.freezeReminderDue);
    final service = context
        .getInheritedWidgetOfExactType<AppServicesScope>()
        ?.services
        .reminders;
    if (service is! FreezeReminders) return const SizedBox.shrink();
    final message = due
        ? s.freezeReminderDue
        : s.freezeReminderWhen(formatRegionalDate(date, regionalLocale));
    return SwitchListTile.adaptive(
      key: const ValueKey('bag-freeze-reminder'),
      contentPadding: EdgeInsets.zero,
      title: Text(s.freezeReminderTitle),
      subtitle: Text(enabled ? '$message ${s.freezeSettingsHint}' : message),
      value: enabled,
      onChanged: onChanged == null
          ? null
          : (value) async {
              if (value) {
                var allowed = false;
                try {
                  allowed = await (service as FreezeReminders)
                      .requestPermission();
                } catch (error, stack) {
                  reportError(error, stack);
                }
                if (!context.mounted) return;
                if (!allowed) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(s.notificationsDenied)),
                  );
                  return;
                }
              }
              onChanged?.call(value);
            },
    );
  }
}

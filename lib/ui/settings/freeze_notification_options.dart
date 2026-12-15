import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/l10n/app_localizations.dart';

class FreezeNotificationOptions extends StatefulWidget {
  const FreezeNotificationOptions({super.key, required this.reminders});
  final FreezeReminders reminders;

  @override
  State<FreezeNotificationOptions> createState() =>
      _FreezeNotificationOptionsState();
}

class _FreezeNotificationOptionsState extends State<FreezeNotificationOptions> {
  late Future<int> _interval = widget.reminders.freezeHours();
  bool _saving = false;

  Future<void> _select(int hours) async {
    setState(() => _saving = true);
    try {
      await widget.reminders.setFreezeHours(hours);
      if (mounted) _interval = Future.value(hours);
    } catch (error, stack) {
      reportError(error, stack);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppLocalizations.of(context).saveFailed)),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return FutureBuilder<int>(
      future: _interval,
      builder: (context, snapshot) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ListTile(
            leading: const Icon(Icons.ac_unit),
            title: Text(s.freezeNotifications),
            subtitle: Text(s.freezeFrequencyHint),
          ),
          if (snapshot.hasError)
            ListTile(
              title: Text(s.dataError),
              trailing: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: s.retry,
                onPressed: () => setState(() {
                  _interval = widget.reminders.freezeHours();
                }),
              ),
            )
          else if (snapshot.data case final selected?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final hours in [0, 4, 8, 12, 24, 48])
                    ChoiceChip(
                      key: ValueKey('freeze-hours-$hours'),
                      label: Text(
                        hours == 0 ? s.freezeOnce : s.freezeEveryHours(hours),
                      ),
                      selected: selected == hours,
                      onSelected: _saving ? null : (_) => _select(hours),
                    ),
                ],
              ),
            )
          else
            const LinearProgressIndicator(),
        ],
      ),
    );
  }
}

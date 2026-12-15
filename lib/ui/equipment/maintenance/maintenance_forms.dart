import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/maintenance_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

Future<void> editReminder(
  BuildContext context,
  MaintenanceRepository repository,
  String methodId, [
  MaintenanceProgress? progress,
]) =>
    showFormSheet<void>(context, _ReminderForm(repository, methodId, progress));

Future<DateTime?> recordMaintenance(
  BuildContext context,
  MaintenanceRepository repository,
  MaintenanceReminder reminder, [
  MaintenanceEvent? event,
]) => showFormSheet<DateTime>(context, _EventForm(repository, reminder, event));

enum _Start { now, date, all }

class _ReminderForm extends StatefulWidget {
  const _ReminderForm(this.repository, this.methodId, this.progress);
  final MaintenanceRepository repository;
  final String methodId;
  final MaintenanceProgress? progress;
  @override
  State<_ReminderForm> createState() => _ReminderFormState();
}

class _ReminderFormState extends State<_ReminderForm> {
  final form = GlobalKey<FormState>();
  MaintenanceReminder? get row => widget.progress?.reminder;
  late String name = row?.name ?? '';
  late int? brews = row?.brewInterval;
  late int? days = row?.dayInterval;
  late int? brewWarning = row?.brewInterval == null ? null : row?.brewWarning;
  late int? dayWarning = row?.dayInterval == null ? null : row?.dayWarning;
  int get brewLead => brews == null ? 0 : brewWarning ?? (brews == 1 ? 0 : 1);
  int get dayLead => days == null ? 0 : dayWarning ?? (days == 1 ? 0 : 1);
  late bool enabled = row?.enabled ?? true;
  late _Start start = row == null
      ? _Start.now
      : row!.startMs == null
      ? _Start.all
      : _Start.date;
  late DateTime date = row?.startMs == null
      ? DateUtils.dateOnly(DateTime.now())
      : DateTime.fromMillisecondsSinceEpoch(row!.startMs!);
  bool saving = false;
  bool invalid = false;

  Future<void> _save() async {
    if (saving) return;
    if (name.trim().isEmpty ||
        (brews == null && days == null) ||
        !validInterval(brews, brewLead) ||
        !validInterval(days, dayLead)) {
      setState(() => invalid = true);
      return;
    }
    setState(() => saving = true);
    final now = DateTime.now().millisecondsSinceEpoch;
    try {
      await widget.repository.save(
        MaintenanceReminder(
          id: row?.id ?? '',
          methodId: widget.methodId,
          name: name.trim(),
          brewInterval: brews,
          dayInterval: days,
          brewWarning: brewLead,
          dayWarning: dayLead,
          enabled: enabled,
          createdMs: row?.createdMs ?? now,
          startMs: switch (start) {
            _Start.now => now,
            _Start.date => date.millisecondsSinceEpoch,
            _Start.all => null,
          },
        ),
      );
      if (mounted) Navigator.pop(context);
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        setState(() => saving = false);
        showOperationError(
          context,
          error,
          AppLocalizations.of(context).saveFailed,
        );
      }
    }
  }

  Widget _number(
    String label,
    int? value,
    ValueChanged<int?> changed, {
    int? hint,
  }) => TextFormField(
    key: ValueKey(label),
    initialValue: value?.toString(),
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(6),
    ],
    decoration: InputDecoration(labelText: label, hintText: hint?.toString()),
    onChanged: (v) => setState(() => changed(int.tryParse(v))),
  );

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return SheetFrame(
      title: row == null ? s.maintenanceAdd : s.maintenanceEdit,
      formKey: form,
      saving: saving,
      onSave: _save,
      showScrollCue: true,
      header: invalid
          ? Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                s.maintenanceInvalid,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            )
          : null,
      children: [
        TextFormField(
          initialValue: name,
          maxLength: 120,
          decoration: InputDecoration(
            labelText: s.maintenanceName,
            hintText: s.maintenanceExample,
          ),
          onChanged: (v) => name = v,
        ),
        Text(s.maintenanceFrequency),
        _number(s.maintenanceBrews, brews, (v) {
          brews = v;
        }),
        if (brews != null)
          _number(
            s.maintenanceBrewLead,
            brewWarning,
            (v) => brewWarning = v,
            hint: brewLead,
          ),
        _number(s.maintenanceDays, days, (v) {
          days = v;
        }),
        if (days != null)
          _number(
            s.maintenanceDayLead,
            dayWarning,
            (v) => dayWarning = v,
            hint: dayLead,
          ),
        if (widget.progress?.lastMs == null) ...[
          DropdownButtonFormField<_Start>(
            key: const ValueKey('maintenance-start'),
            initialValue: start,
            isExpanded: true,
            decoration: InputDecoration(labelText: s.maintenanceStart),
            items: [
              DropdownMenuItem(
                value: _Start.now,
                child: Text(s.maintenanceNow),
              ),
              DropdownMenuItem(
                value: _Start.date,
                child: Text(s.maintenanceSince),
              ),
              DropdownMenuItem(
                value: _Start.all,
                child: Text(s.maintenanceAll),
              ),
            ],
            onChanged: (v) => setState(() => start = v!),
          ),
          if (start == _Start.date)
            _DateButton(date, (d) => setState(() => date = d)),
        ],
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.maintenanceEnabled),
          value: enabled,
          onChanged: (v) => setState(() => enabled = v),
        ),
      ],
    );
  }
}

class _EventForm extends StatefulWidget {
  const _EventForm(this.repository, this.reminder, this.event);
  final MaintenanceRepository repository;
  final MaintenanceReminder reminder;
  final MaintenanceEvent? event;
  @override
  State<_EventForm> createState() => _EventFormState();
}

class _EventFormState extends State<_EventForm> {
  final form = GlobalKey<FormState>();
  late DateTime date = widget.event == null
      ? DateTime.now()
      : DateTime.fromMillisecondsSinceEpoch(widget.event!.timeMs);
  late String notes = widget.event?.notes ?? '';
  bool saving = false;

  Future<void> _save() async {
    if (saving) return;
    setState(() => saving = true);
    try {
      await widget.repository.record(
        MaintenanceEvent(
          id: widget.event?.id ?? '',
          reminderId: widget.reminder.id,
          timeMs: date.millisecondsSinceEpoch,
          notes: notes.trim(),
        ),
      );
      if (mounted) Navigator.pop(context, date);
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        setState(() => saving = false);
        showOperationError(
          context,
          error,
          AppLocalizations.of(context).saveFailed,
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return SheetFrame(
      title: widget.reminder.name,
      formKey: form,
      saving: saving,
      onSave: _save,
      children: [
        _DateButton(date, (d) => setState(() => date = d)),
        TextFormField(
          initialValue: notes,
          minLines: 2,
          maxLines: 4,
          maxLength: 2000,
          decoration: InputDecoration(labelText: s.notes),
          onChanged: (v) => notes = v,
        ),
      ],
    );
  }
}

class _DateButton extends StatelessWidget {
  const _DateButton(this.date, this.changed);
  final DateTime date;
  final ValueChanged<DateTime> changed;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    label: Text(formatRegionalDateTime(date, regionalLocale)),
    icon: const Icon(Icons.event_outlined),
    onPressed: () async {
      final day = await showDatePicker(
        context: context,
        locale: regionalLocale,
        initialDate: date,
        firstDate: DateTime(1970),
        lastDate: DateTime.now(),
      );
      if (day == null || !context.mounted) return;
      final time = await showTimePicker(
        context: context,
        initialTime: TimeOfDay.fromDateTime(date),
      );
      if (time == null) return;
      final picked = DateTime(
        day.year,
        day.month,
        day.day,
        time.hour,
        time.minute,
      );
      final now = DateTime.now();
      changed(picked.isAfter(now) ? now : picked);
    },
  );
}

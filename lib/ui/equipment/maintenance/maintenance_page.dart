import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/maintenance_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/equipment/maintenance/maintenance_forms.dart';
import 'package:holybeans/ui/equipment/maintenance/maintenance_progress.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';

class MaintenancePage extends StatefulWidget {
  const MaintenancePage({
    super.key,
    required this.repository,
    required this.method,
  });
  final MaintenanceRepository repository;
  final BrewMethod method;

  @override
  State<MaintenancePage> createState() => _MaintenancePageState();
}

class _MaintenancePageState extends State<MaintenancePage> {
  MaintenanceRepository get repository => widget.repository;
  late final history = repository.history(widget.method.id);

  Future<void> _confirm(String question, Future<void> Function() remove) async {
    final s = AppLocalizations.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(question),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await remove();
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) showOperationError(context, error, s.saveFailed);
    }
  }

  Widget _menu(VoidCallback edit, VoidCallback remove) {
    final s = AppLocalizations.of(context);
    return PopupMenuButton<String>(
      tooltip: s.actions,
      onSelected: (action) => action == 'edit' ? edit() : remove(),
      itemBuilder: (_) => [
        PopupMenuItem(value: 'edit', child: Text(s.menuEdit)),
        PopupMenuItem(value: 'delete', child: Text(s.delete)),
      ],
    );
  }

  Widget _card(MaintenanceProgress progress) {
    final s = AppLocalizations.of(context);
    final r = progress.reminder;
    void edit() => editReminder(context, repository, r.methodId, progress);
    return Card(
      key: ValueKey(r.id),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MaintenanceSummary(
            progress: progress,
            onTap: edit,
            trailing: _menu(
              edit,
              () =>
                  _confirm(s.maintenanceDelete, () => repository.delete(r.id)),
            ),
          ),
          if (progress.lastMs case final last?)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                '${s.maintenanceLast} · ${formatRegionalDateTime(DateTime.fromMillisecondsSinceEpoch(last), regionalLocale)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              onPressed: () => recordMaintenance(context, repository, r),
              icon: const Icon(Icons.done),
              label: Text(s.maintenanceDone),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.maintenanceTitle)),
      body: SafeArea(
        child: MaintenanceView(
          repository: repository,
          methodId: widget.method.id,
          builder: (rows) {
            final reminders = {
              for (final row in rows) row.reminder.id: row.reminder,
            };
            return StreamBuilder<List<MaintenanceEvent>>(
              stream: history,
              builder: (context, snapshot) {
                final events = snapshot.data ?? const <MaintenanceEvent>[];
                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: rows.length + events.length + 2,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return ListTile(
                        title: Text(
                          widget.method.name,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        subtitle: rows.isEmpty
                            ? Text(s.maintenanceIntro)
                            : null,
                      );
                    }
                    if (index <= rows.length) return _card(rows[index - 1]);
                    if (index == rows.length + 1) {
                      return Column(
                        children: [
                          OutlinedButton.icon(
                            onPressed: () => editReminder(
                              context,
                              repository,
                              widget.method.id,
                            ),
                            icon: const Icon(Icons.add),
                            label: Text(s.maintenanceAdd),
                          ),
                          if (snapshot.hasError) Text(s.dataError),
                          if (events.isNotEmpty)
                            ListTile(
                              title: Text(
                                s.navHistory,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                            ),
                        ],
                      );
                    }
                    final event = events[index - rows.length - 2];
                    final r = reminders[event.reminderId];
                    if (r == null) return const SizedBox.shrink();
                    void edit() =>
                        recordMaintenance(context, repository, r, event);
                    return ListTile(
                      title: Text(r.name),
                      subtitle: Text(
                        [
                          formatRegionalDateTime(
                            DateTime.fromMillisecondsSinceEpoch(event.timeMs),
                            regionalLocale,
                          ),
                          if (event.notes.isNotEmpty) event.notes,
                        ].join('\n'),
                      ),
                      onTap: edit,
                      trailing: _menu(
                        edit,
                        () => _confirm(
                          s.maintenanceDeleteEvent,
                          () => repository.deleteEvent(event.id),
                        ),
                      ),
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }
}

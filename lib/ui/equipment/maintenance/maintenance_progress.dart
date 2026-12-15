import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/maintenance_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/equipment/maintenance/maintenance_forms.dart';

/// Keep the subscription stable through rebuilds of the brew form and refresh
/// calendar intervals on the next local day, including after sleep.
class MaintenanceView extends StatefulWidget {
  const MaintenanceView({
    super.key,
    required this.repository,
    required this.methodId,
    required this.builder,
  });

  final MaintenanceRepository repository;
  final String methodId;
  final Widget Function(List<MaintenanceProgress>) builder;

  @override
  State<MaintenanceView> createState() => _MaintenanceViewState();
}

class _MaintenanceViewState extends State<MaintenanceView>
    with WidgetsBindingObserver {
  late Stream<List<MaintenanceProgress>> stream;
  Timer? timer;
  late DateTime tomorrow;

  void _subscribe() {
    stream = widget.repository.watch(widget.methodId);
    final now = DateTime.now();
    tomorrow = nextLocalDayStart(now);
    timer?.cancel();
    timer = Timer(tomorrow.difference(now), () => setState(_subscribe));
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
  }

  @override
  void didUpdateWidget(MaintenanceView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.methodId != oldWidget.methodId ||
        widget.repository != oldWidget.repository) {
      _subscribe();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        nextLocalDayStart(DateTime.now()) != tomorrow) {
      setState(_subscribe);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<MaintenanceProgress>>(
        key: ValueKey(widget.methodId),
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Text(AppLocalizations.of(context).dataError);
          }
          if (!snapshot.hasData) return const SizedBox.shrink();
          return widget.builder(snapshot.requireData);
        },
      );
}

class MaintenanceSummary extends StatelessWidget {
  const MaintenanceSummary({
    super.key,
    required this.progress,
    this.onTap,
    this.trailing,
  });

  final MaintenanceProgress progress;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final r = progress.reminder;
    final state = progress.state;
    final color = !r.enabled
        ? colors.outline
        : switch (state) {
            MaintenanceState.due => colors.error,
            MaintenanceState.soon =>
              theme.brightness == Brightness.dark
                  ? Colors.amber.shade300
                  : Colors.orange.shade900,
            MaintenanceState.normal => colors.primary,
          };
    final counts = [
      if (r.brewInterval case final n?) s.maintenanceUsage(progress.brews, n),
      if (r.dayInterval case final n?) s.maintenanceTime(progress.days, n),
    ];
    final status = !r.enabled
        ? s.maintenanceOff
        : switch (state) {
            MaintenanceState.due => s.maintenanceDue,
            MaintenanceState.soon => [
              if (r.brewInterval case final n?
                  when n - progress.brews <= r.brewWarning)
                s.maintenanceBrewsLeft(n - progress.brews),
              if (r.dayInterval case final n?
                  when n - progress.days <= r.dayWarning)
                s.maintenanceDaysLeft(n - progress.days),
            ].join(' · '),
            MaintenanceState.normal => null,
          };
    return ListTile(
      leading: Icon(
        !r.enabled
            ? Icons.pause_circle_outline
            : state == MaintenanceState.due
            ? Icons.error_outline
            : Icons.build_outlined,
        color: color,
      ),
      title: Text(r.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(counts.join(' · ')),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: LinearProgressIndicator(
              value: progress.fraction.clamp(0, 1),
              color: color,
            ),
          ),
          if (status != null)
            Text(
              status,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
        ],
      ),
      trailing: trailing,
      onTap: onTap,
    );
  }
}

class BrewMaintenanceNotice extends StatelessWidget {
  const BrewMaintenanceNotice({
    super.key,
    required this.methodId,
    required this.onRecorded,
    required this.repository,
  });

  final String methodId;
  final ValueChanged<DateTime> onRecorded;
  final MaintenanceRepository repository;

  @override
  Widget build(BuildContext context) => MaintenanceView(
    repository: repository,
    methodId: methodId,
    builder: (rows) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final row in rows)
          if (row.reminder.enabled && row.state != MaintenanceState.normal)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Column(
                children: [
                  MaintenanceSummary(progress: row),
                  TextButton.icon(
                    onPressed: () async {
                      final date = await recordMaintenance(
                        context,
                        repository,
                        row.reminder,
                      );
                      if (date != null && context.mounted) onRecorded(date);
                    },
                    icon: const Icon(Icons.done),
                    label: Text(AppLocalizations.of(context).maintenanceDone),
                  ),
                ],
              ),
            ),
      ],
    ),
  );
}

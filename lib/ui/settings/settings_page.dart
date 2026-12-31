import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/core/diagnostics.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/preferences/rate_reminder_settings.dart';
import 'package:holybeans/data/services/device_feedback.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/data/services/scale.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/share_templates_page.dart';
import 'package:holybeans/ui/coffee_maze/coffee_maze_page.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/scale/scale_readout.dart';
import 'package:holybeans/ui/settings/brew_monitor_tile.dart';
import 'package:holybeans/ui/settings/brew_parameters_page.dart';
import 'package:holybeans/ui/settings/coffee_corrections_page.dart';
import 'package:holybeans/ui/settings/diagnostics_page.dart';
import 'package:holybeans/ui/settings/freeze_notification_options.dart';
import 'package:holybeans/ui/settings/optimize_photos_tile.dart';
import 'package:holybeans/ui/settings/portal_section.dart';
import 'package:holybeans/ui/settings/pressure_sensor_section.dart';
import 'package:holybeans/ui/settings/refractometer_section.dart';
import 'package:holybeans/ui/settings/scale_section.dart';

/// App-wide preferences and data tools that do not belong to a single tab.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    this.services,
    super.key,
    required this.locale,
    required this.onLocaleChanged,
    this.showHomeCaffeine = true,
    this.onHomeCaffeineChanged,
    required this.onExportBackup,
    required this.onExportCsv,
    required this.onImportBackup,
    this.backupTiles,
    this.backupSummary,
    this.onImportBeanconqueror,
    this.onImportBeanstats,
    this.onConfigureLoffee,
    this.onFillPoursFromCurves,
  });

  final AppServices? services;

  /// The explicitly chosen app locale, or null when following the system.
  final Locale? locale;
  final ValueChanged<Locale?> onLocaleChanged;
  final bool showHomeCaffeine;
  final ValueChanged<bool>? onHomeCaffeineChanged;
  final Future<void> Function() onExportBackup;

  /// Shares every brew as CSV for spreadsheets.
  final VoidCallback onExportCsv;
  final Future<void> Function() onImportBackup;

  /// Automatic copies and the daily copy folder, below the manual backup.
  final Widget? backupTiles;
  final Widget? backupSummary;

  /// Imports a BeanConqueror export; hidden without it.
  final VoidCallback? onImportBeanconqueror;
  final VoidCallback? onImportBeanstats;

  /// Changes the device credential for Loffee Labs.
  final VoidCallback? onConfigureLoffee;

  /// Fills blooms and pours of saved filter brews from their curves.
  final VoidCallback? onFillPoursFromCurves;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late final services = widget.services ?? AppServicesScope.read(context);
  late final _version = const DeviceFeedback().appVersion();
  Timer? _versionTapTimer;
  int _versionTaps = 0;
  bool _gameOpen = false;
  void _tapVersion() {
    if (_gameOpen) return;
    _versionTapTimer?.cancel();
    _versionTaps++;
    if (_versionTaps < 5) {
      _versionTapTimer = Timer(
        const Duration(milliseconds: 900),
        () => _versionTaps = 0,
      );
      return;
    }
    _versionTaps = 0;
    _gameOpen = true;
    unawaited(
      Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => const CoffeeMazePage()))
          .whenComplete(() => _gameOpen = false),
    );
  }

  @override
  void dispose() {
    _versionTapTimer?.cancel();
    super.dispose();
  }

  late String? languageCode = widget.locale?.languageCode;
  late bool _showHomeCaffeine = widget.showHomeCaffeine;

  Future<void> _setReminder(int? minutes) async {
    final s = AppLocalizations.of(context);
    if (minutes != null && !(await services.reminders!.requestPermission())) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.notificationsDenied)));
      }
      return;
    }
    await services.reminderSettings.saveMinutes(minutes);
  }

  void _selectLanguage(String? code) {
    setState(() => languageCode = code);
    widget.onLocaleChanged(code == null ? null : Locale(code));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final devices = <PairedDevice>[
      ?services.scale,
      ?services.portalSensor,
      ?services.pressureSensor,
      ?services.refractometer,
    ];
    Widget entry(
      String key,
      IconData icon,
      String title,
      VoidCallback open, {
      Widget? subtitle,
    }) => ListTile(
      key: ValueKey('settings-$key'),
      leading: Icon(icon),
      title: Text(title, style: Theme.of(context).textTheme.titleSmall),
      subtitle: subtitle,
      subtitleTextStyle: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: open,
    );
    final language = switch (languageCode) {
      'en' => 'English',
      'es' => 'Español',
      _ => s.systemLanguage,
    };
    return Scaffold(
      appBar: AppBar(title: Text(s.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SectionLabel(s.settingsJournal),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                entry(
                  'preparation',
                  Icons.tune_rounded,
                  s.settingsPreparation,
                  () => _openPreparation(s),
                  subtitle: Text(
                    services.scale == null
                        ? s.settingsFieldsHint
                        : s.settingsFieldsChartHint,
                  ),
                ),
                if (services.reminders case final FreezeReminders reminders)
                  entry(
                    'notifications',
                    Icons.notifications_outlined,
                    s.settingsNotifications,
                    () => _openSection(s.settingsNotifications, [
                      FreezeNotificationOptions(reminders: reminders),
                    ]),
                    subtitle: Text(s.freezeNotifications),
                  ),
                if (devices.isNotEmpty)
                  ListenableBuilder(
                    listenable: Listenable.merge(devices),
                    builder: (context, _) {
                      final paired = devices.fold<int>(
                        0,
                        (count, device) =>
                            count +
                            switch (device) {
                              Scale() => device.rememberedScales.length,
                              _ when device.name?.trim().isNotEmpty ?? false =>
                                1,
                              _ => 0,
                            },
                      );
                      final summary = [
                        s.settingsPaired(paired),
                        if (devices.any(
                          (d) => d.status == DeviceStatus.bluetoothOff,
                        ))
                          s.settingsBluetoothOff,
                      ].join(' · ');
                      return entry(
                        'devices',
                        Icons.bluetooth_rounded,
                        s.settingsDevices,
                        () => _openDevices(s),
                        subtitle: Text(summary),
                      );
                    },
                  ),
              ],
            ),
          ),
          _SectionLabel(s.settingsData),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                entry(
                  'backup',
                  Icons.backup_outlined,
                  s.settingsBackups,
                  () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => _BackupPage(settings: widget),
                    ),
                  ),
                  subtitle: widget.backupSummary,
                ),
                entry(
                  'transfers',
                  Icons.import_export_rounded,
                  s.settingsTransfers,
                  () => _openTransfers(s),
                  subtitle:
                      widget.onImportBeanconqueror != null &&
                          widget.onImportBeanstats != null
                      ? Text(s.settingsTransfersHint)
                      : Text(s.exportBrewsCsv),
                ),
              ],
            ),
          ),
          _SectionLabel(s.settingsApp),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                entry(
                  'language',
                  Icons.language_rounded,
                  s.language,
                  () => _chooseLanguage(s),
                  subtitle: Text(language),
                ),
                entry(
                  'advanced',
                  Icons.build_outlined,
                  s.settingsAdvanced,
                  () => _openAdvanced(s),
                  subtitle:
                      services.photos != null &&
                          widget.onConfigureLoffee != null
                      ? Text(s.settingsAdvancedHint)
                      : Text(s.correctCoffees),
                ),
                if (Diagnostics.current case final reports?)
                  entry(
                    'reports',
                    Icons.bug_report_outlined,
                    s.reportsTitle,
                    () => DiagnosticsPage.open(context, reports),
                  ),
                if (widget.onHomeCaffeineChanged case final onChanged?)
                  SwitchListTile(
                    key: const ValueKey('settings-home-caffeine'),
                    secondary: const Icon(Icons.home_outlined),
                    title: Text(
                      s.showHomeCaffeine,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    value: _showHomeCaffeine,
                    onChanged: (show) {
                      setState(() => _showHomeCaffeine = show);
                      onChanged(show);
                    },
                  ),
              ],
            ),
          ),
          FutureBuilder<String?>(
            future: _version,
            builder: (context, snapshot) {
              final version = snapshot.data;
              if (version == null) return const SizedBox.shrink();
              return TextButton(
                key: const ValueKey('app-version'),
                onPressed: _tapVersion,
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context)
                      .colorScheme
                      .onSurfaceVariant,
                ),
                child: Text('${s.appVersionLabel} $version'),
              );
            },
          ),
        ],
      ),
    );
  }

  void _openSection(String title, List<Widget> children) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: Text(title)),
          body: ListView(
            padding: const EdgeInsets.only(bottom: 24),
            children: children,
          ),
        ),
      ),
    );
  }

  void _openPreparation(AppLocalizations s) =>
      _openSection(s.settingsPreparation, [
        ListTile(
          key: const ValueKey('brew-parameters'),
          leading: const Icon(Icons.tune_rounded),
          title: Text(s.brewParameters),
          subtitle: Text(s.brewParametersHint),
          isThreeLine: true,
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  BrewParametersPage(settings: services.parameterSettings),
            ),
          ),
        ),
        if (services.scale != null)
          BrewMonitorTile(settings: services.brewMonitor),
        if (services.reminders != null) ...[
          const Divider(height: 24),
          _ReminderOptions(
            stream: services.reminderSettings.watchMinutes(),
            onChanged: _setReminder,
          ),
        ],
        ListTile(
          key: const ValueKey('share-templates'),
          leading: const Icon(Icons.edit_note_rounded),
          title: Text(s.shareTemplates),
          subtitle: Text(s.shareTemplatesHint),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  ShareTemplatesPage(settings: services.templateSettings),
            ),
          ),
        ),
      ]);

  void _openDevices(AppLocalizations s) => _openSection(s.settingsDevices, [
    if (services.scale case final scale?)
      _deviceTile(
        'settings-scale',
        s.scaleSection,
        Icons.scale_outlined,
        ScaleSection(scale: scale),
        device: scale,
        status: scaleStatusLabel,
      ),
    if (services.portalSensor case final portal?)
      _deviceTile(
        'settings-portal',
        'Belka Portal',
        Icons.sensors,
        PortalSection(sensor: portal),
        device: portal,
        status: pressureSensorStatusLabel,
      ),
    if (services.pressureSensor case final sensor?)
      _deviceTile(
        'settings-pressure',
        s.sensorSection,
        Icons.speed_rounded,
        PressureSensorSection(sensor: sensor),
        device: sensor,
        status: pressureSensorStatusLabel,
      ),
    if (services.refractometer case final refractometer?)
      _deviceTile(
        'settings-refractometer',
        s.refractometerSection,
        Icons.science_outlined,
        RefractometerSection(refractometer: refractometer),
        device: refractometer,
        status: refractometerStatusLabel,
      ),
  ]);

  void _openTransfers(AppLocalizations s) => _openSection(s.settingsTransfers, [
    if (widget.onImportBeanconqueror case final onImport?)
      ListTile(
        key: const ValueKey('import-beanconqueror'),
        leading: const Icon(Icons.move_to_inbox_outlined),
        title: Text(s.bqImport),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onImport,
      ),
    if (widget.onImportBeanstats case final onImport?)
      ListTile(
        key: const ValueKey('import-beanstats'),
        leading: const Icon(Icons.move_to_inbox_outlined),
        title: Text(s.beanstatsImport),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onImport,
      ),
    ListTile(
      key: const ValueKey('export-brews-csv'),
      leading: const Icon(Icons.table_chart_outlined),
      title: Text(s.exportBrewsCsv),
      subtitle: Text(s.exportBrewsCsvHint),
      onTap: widget.onExportCsv,
    ),
  ]);

  void _openAdvanced(AppLocalizations s) => _openSection(s.settingsAdvanced, [
    _SectionLabel(s.settingsMaintenance),
    if (services.photos case final store?) OptimizePhotosTile(store: store),
    ListTile(
      leading: const Icon(Icons.spellcheck),
      title: Text(s.correctCoffees),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => CoffeeCorrectionsPage(
            database: services.database,
            exportBackup: widget.onExportBackup,
          ),
        ),
      ),
    ),
    if (widget.onFillPoursFromCurves case final onFill?)
      ListTile(
        key: const ValueKey('pours-from-curves'),
        leading: const Icon(Icons.auto_graph_rounded),
        title: Text(s.poursFromCurvesTitle),
        subtitle: Text(s.poursFromCurvesHint),
        onTap: onFill,
      ),
    if (widget.onConfigureLoffee != null) _SectionLabel(s.settingsIntegrations),
    if (widget.onConfigureLoffee case final onConfigure?)
      ListTile(
        key: const ValueKey('loffee-key-settings'),
        leading: const Icon(Icons.key_outlined),
        title: Text(s.loffeeKeyTitle),
        subtitle: Text(s.loffeeKeySettingsHint),
        onTap: onConfigure,
      ),
  ]);

  Future<void> _chooseLanguage(AppLocalizations s) =>
      showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (code, label) in [
                  (null, s.systemLanguage),
                  ('es', 'Español'),
                  ('en', 'English'),
                ])
                  ListTile(
                    key: ValueKey('language-${code ?? 'system'}'),
                    title: Text(label),
                    selected: languageCode == code,
                    trailing: languageCode == code
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () {
                      Navigator.pop(sheetContext);
                      _selectLanguage(code);
                    },
                  ),
              ],
            ),
          ),
        ),
      );

  /// A device's entry, with the one paired and its state underneath so it
  /// is known before opening it.
  Widget _deviceTile(
    String key,
    String title,
    IconData icon,
    Widget section, {
    required PairedDevice device,
    required String Function(AppLocalizations, DeviceStatus) status,
  }) => ListenableBuilder(
    listenable: device,
    builder: (context, _) {
      final s = AppLocalizations.of(context);
      return ListTile(
        key: ValueKey(key),
        leading: Icon(icon),
        title: Text(title),
        subtitle: switch (device.name) {
          final name? when name.trim().isNotEmpty => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name),
              Tooltip(
                message: status(s, device.status),
                excludeFromSemantics: true,
                child: Text(
                  status(s, device.status),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          _ => Text(s.deviceNotPaired),
        },
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(title: Text(title)),
              body: ListView(
                padding: const EdgeInsets.all(16),
                children: [section],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _BackupPage extends StatefulWidget {
  const _BackupPage({required this.settings});
  final SettingsPage settings;
  @override
  State<_BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<_BackupPage> {
  bool _backupBusy = false;

  Future<void> _runBackup(
    Future<void> Function() work,
    String failureMessage,
  ) async {
    if (_backupBusy) return;
    setState(() => _backupBusy = true);
    final navigator = Navigator.of(context, rootNavigator: true);
    final text = AppLocalizations.of(context).backupWorking;
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          key: const ValueKey('backup-progress'),
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 24),
              Expanded(child: Text(text)),
            ],
          ),
        ),
      ),
    );
    navigator.push(progress);
    try {
      await work();
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(failureMessage)));
      }
    } finally {
      // A restore confirmation may be above this route; never pop that instead.
      if (navigator.mounted && progress.isActive) {
        navigator.removeRoute(progress);
      }
      if (mounted) setState(() => _backupBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.settingsBackups)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.settings.backupSummary case final summary?) ...[
                    DefaultTextStyle(
                      style: Theme.of(context).textTheme.titleMedium!
                          .copyWith(fontWeight: FontWeight.w700),
                      child: summary,
                    ),
                    const SizedBox(height: 10),
                  ],
                  Text(
                    s.backupElsewhere,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 16),
                  Material(
                    color: Theme.of(context).colorScheme.primary,
                    shape: const StadiumBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      leading: const Icon(Icons.ios_share_rounded),
                      iconColor: Theme.of(context).colorScheme.onPrimary,
                      textColor: Theme.of(context).colorScheme.onPrimary,
                      title: Text(
                        s.exportBackup,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                      enabled: !_backupBusy,
                      onTap: () => _runBackup(
                        widget.settings.onExportBackup,
                        s.backupFailed,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (widget.settings.backupTiles case final tiles?) ...[
            _SectionLabel(s.backupPlaces),
            Card(clipBehavior: Clip.antiAlias, child: tiles),
          ],
          _SectionLabel(s.backupRecover),
          Card(
            child: ListTile(
              leading: const Icon(Icons.restore_rounded),
              title: Text(s.importBackup),
              enabled: !_backupBusy,
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () =>
                  _runBackup(widget.settings.onImportBackup, s.restoreFailed),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(12, 16, 12, 8),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}

class _ReminderOptions extends StatelessWidget {
  const _ReminderOptions({required this.stream, required this.onChanged});
  final Stream<int?> stream;
  final ValueChanged<int?> onChanged;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return StreamBuilder<int?>(
      stream: stream,
      builder: (context, snapshot) {
        final minutes = snapshot.data;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile.adaptive(
              key: const ValueKey('rate-reminder-toggle'),
              secondary: const Icon(Icons.notifications_outlined),
              title: Text(s.rateReminder),
              subtitle: Text(s.rateReminderHint),
              value: minutes != null,
              onChanged: snapshot.connectionState == ConnectionState.waiting
                  ? null
                  : (on) => onChanged(
                      on ? RateReminderSettings.defaultMinutes : null,
                    ),
            ),
            if (minutes != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(72, 0, 16, 8),
                child: Wrap(
                  spacing: 8,
                  children: [
                    for (final delay in RateReminderSettings.delays)
                      ChoiceChip(
                        label: Text(s.minutesShort(delay)),
                        selected: minutes == delay,
                        onSelected: (_) => onChanged(delay),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/core/diagnostics.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:url_launcher/url_launcher.dart';

class DiagnosticsPage extends StatefulWidget {
  const DiagnosticsPage({super.key, required this.reports});
  final Diagnostics reports;

  static void open(BuildContext context, Diagnostics reports) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => DiagnosticsPage(reports: reports)),
    );
  }

  @override
  State<DiagnosticsPage> createState() => _DiagnosticsPageState();
}

class _DiagnosticsPageState extends State<DiagnosticsPage> {
  Diagnostics get reports => widget.reports;
  bool busy = false;

  Future<bool> _confirm([Diagnostic? report]) async {
    final s = AppLocalizations.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            scrollable: true,
            title: Text(report == null ? s.reportsAutomatic : s.reportsReview),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.reportsPrivacy),
                const SizedBox(height: 12),
                if (report == null)
                  Text(s.reportsConsent)
                else
                  SelectableText(report.payload(automatic: false)),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(s.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(report == null ? s.reportsEnable : s.reportsSend),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _toggle(bool enabled) async {
    if (enabled && !await _confirm()) return;
    if (!mounted) return;
    setState(() => busy = true);
    final saved = await reports.setAutomatic(enabled);
    if (!mounted) return;
    setState(() => busy = false);
    if (!saved) _notice(AppLocalizations.of(context).reportsSaveError);
  }

  void _notice(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _send(Diagnostic report) async {
    if (!await _confirm(report) || !mounted) return;
    setState(() => busy = true);
    final id = await reports.sendManual(report);
    if (!mounted) return;
    setState(() => busy = false);
    final s = AppLocalizations.of(context);
    if (id == null) return _notice(s.reportsSendError);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(s.reportsSent),
        content: SelectableText(id),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).okButtonLabel),
          ),
        ],
      ),
    );
  }

  Future<void> _policy() async {
    final s = AppLocalizations.of(context);
    final path = s.localeName.startsWith('es') ? '/es/' : '/';
    try {
      if (await launchUrl(
        Uri.https('holybeans.jacortes.me', path),
        mode: LaunchMode.externalApplication,
      )) {
        return;
      }
    } on Exception {
      // The address remains available without a browser.
    }
    if (mounted) _notice('https://holybeans.jacortes.me$path');
  }

  String _feature(AppLocalizations s, ReportArea area) => switch (area) {
    ReportArea.drive => 'Google Drive',
    ReportArea.piston => 'Meticulous · ${s.pistonTitle}',
    ReportArea.importData => s.settingsTransfers,
    ReportArea.startup => s.reportsStartup,
    ReportArea.framework ||
    ReportArea.async ||
    ReportArea.handled => s.appTitle,
  };

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final recent = reports.recent;
    return Scaffold(
      appBar: AppBar(title: Text(s.reportsTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Text(s.reportsPrivacy),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(onPressed: _policy, child: Text(s.reportsPolicy)),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: reports.automatic,
            onChanged: busy ? null : _toggle,
            title: Text(s.reportsAutomatic),
            subtitle: Text(s.reportsConsent),
          ),
          if (busy) const LinearProgressIndicator(),
          const Divider(),
          Text(s.reportsRecent, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(recent.isEmpty ? s.reportsEmpty : s.reportsSession),
          for (final entry in recent.indexed)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${_feature(s, entry.$2.area)} · ${entry.$2.kind}'),
              subtitle: Text(s.reportsReview),
              leading: Text('${entry.$1 + 1}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: busy ? null : () => _send(entry.$2),
            ),
          if (recent.isNotEmpty)
            TextButton.icon(
              onPressed: busy ? null : () => setState(reports.clear),
              icon: const Icon(Icons.delete_outline),
              label: Text(s.reportsClear),
            ),
        ],
      ),
    );
  }
}

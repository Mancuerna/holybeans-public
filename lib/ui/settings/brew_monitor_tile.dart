import 'package:flutter/material.dart';
import 'package:holybeans/data/preferences/brew_monitor_settings.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';

class BrewMonitorTile extends StatelessWidget {
  const BrewMonitorTile({super.key, required this.settings});

  final BrewMonitorSettings settings;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    String label(BrewMonitorMode mode) => switch (mode) {
      BrewMonitorMode.manual => s.brewMonitorManual,
      BrewMonitorMode.rotate => s.brewMonitorRotate,
      BrewMonitorMode.onStart => s.brewMonitorStart,
    };
    return ListenableBuilder(
      listenable: settings,
      builder: (context, _) => ListTile(
        leading: const Icon(Icons.fullscreen_rounded),
        title: Text(s.brewMonitorTitle),
        subtitle: Text(label(settings.mode)),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () async {
          final selected = await showJournalSheet<BrewMonitorMode>(
            context,
            (context) => JournalSheet(
              title: s.brewMonitorTitle,
              children: [
                for (final mode in BrewMonitorMode.values)
                  SheetChoice(
                    label: label(mode),
                    selected: mode == settings.mode,
                    subtitle: Text(switch (mode) {
                      BrewMonitorMode.manual => s.brewMonitorManualHint,
                      BrewMonitorMode.rotate => s.brewMonitorRotateHint,
                      BrewMonitorMode.onStart => s.brewMonitorStartHint,
                    }),
                    onTap: () => Navigator.pop(context, mode),
                  ),
              ],
            ),
          );
          if (selected == null || selected == settings.mode) return;
          try {
            await settings.save(selected);
          } on Object {
            if (context.mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text(s.saveFailed)));
            }
          }
        },
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/l10n/app_localizations.dart';

Future<Map<String, NanoFact>> reviewNanoSuggestions(
  BuildContext context,
  NanoSuggestions suggestions,
) async {
  final s = AppLocalizations.of(context);
  final facts = suggestions.facts;
  final selected = facts.keys.toSet();
  final labels = {
    'country': s.country,
    'region': s.region,
    'farm': s.farm,
    'producer': s.producer,
    'variety': s.variety,
    'process': s.process,
    'harvest': s.harvest,
    'tastingNotes': s.nanoNotes,
  };
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) => AlertDialog(
        scrollable: true,
        title: Text(s.nanoReview),
        content: facts.isEmpty
            ? Text(switch (suggestions.notice) {
                NanoNotice.skipped => s.nanoSkipped,
                NanoNotice.failed => s.nanoFailure,
                _ => s.nanoEmpty,
              })
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final entry in facts.entries)
                    CheckboxListTile(
                      value: selected.contains(entry.key),
                      title: Text(
                        '${labels[entry.key]} · ${entry.value.value}',
                      ),
                      subtitle: Text(entry.value.quote),
                      onChanged: (on) => update(() {
                        if (on == true) {
                          selected.add(entry.key);
                        } else {
                          selected.remove(entry.key);
                        }
                      }),
                    ),
                ],
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.nanoContinue),
          ),
        ],
      ),
    ),
  );
  return accepted == true ? {for (final k in selected) k: facts[k]!} : {};
}

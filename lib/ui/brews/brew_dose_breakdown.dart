import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/frozen_doses.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';

/// Show the recorded split in history without requiring a deletion preview.
class BrewDoseBreakdown extends StatelessWidget {
  const BrewDoseBreakdown({
    super.key,
    required this.brew,
    required this.portions,
  });

  final Brew brew;
  final List<FrozenPortion> portions;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final doses = brew.frozenDoses;
    final fresh =
        (brew.doseGrams ?? 0) - doses.values.fold(0.0, (a, b) => a + b);
    final labels = {for (final p in portions) p.id: p.label};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(s.chooseDoseSource, style: Theme.of(context).textTheme.labelLarge),
        for (final entry in doses.entries)
          Text(
            '${labels[entry.key] ?? s.frozen} · ${fieldNumber(entry.value)} g',
          ),
        if (fresh > stockTolerance)
          Text('${s.brewUnfrozen} · ${fieldNumber(fresh)} g'),
      ],
    );
  }
}

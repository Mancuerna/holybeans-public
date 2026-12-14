import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// Keep extra input off the recipe until someone shares a pot.
class PercentageTile extends StatelessWidget {
  const PercentageTile({
    super.key,
    required this.title,
    required this.percent,
    required this.onChanged,
    this.personal = false,
    this.max = 100,
  });
  final String title;
  final int percent;
  final ValueChanged<int> onChanged;
  final bool personal;
  final int max;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final choices = {
      100: s.caffeineFull,
      50: s.caffeineHalf,
      0: s.caffeineNone,
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(personal ? choices[percent] ?? '$percent%' : '$percent%'),
      trailing: const Icon(Icons.edit_outlined),
      onTap: () async {
        var selection = percent;
        final result = await showDialog<int>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, change) => AlertDialog(
              scrollable: true,
              title: Text(title),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (personal)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final option in choices.entries)
                          ChoiceChip(
                            label: Text(option.value),
                            selected: selection == option.key,
                            onSelected: (_) =>
                                change(() => selection = option.key),
                          ),
                      ],
                    ),
                  Text(
                    '$selection%',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Slider(
                    value: selection.toDouble(),
                    max: max.toDouble(),
                    divisions: max,
                    label: '$selection%',
                    semanticFormatterCallback: (v) => '${v.round()}%',
                    onChanged: (v) => change(() => selection = v.round()),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(s.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, selection),
                  child: Text(s.save),
                ),
              ],
            ),
          ),
        );
        if (result != null && context.mounted) onChanged(result);
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// Keep extra input off the recipe until someone shares a pot.
class PercentageTile extends StatelessWidget {
  const PercentageTile({
    super.key,
    required this.title,
    required this.percent,
    required this.onChanged,
  });
  final String title;
  final int percent;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final choices = _shareChoices(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(title),
      subtitle: Text(choices[percent] ?? '$percent%'),
      trailing: const Icon(Icons.edit_outlined),
      onTap: () => adjustConsumption(context, title, percent, onChanged),
    );
  }
}

Map<int, String> _shareChoices(BuildContext context) {
  final s = AppLocalizations.of(context);
  return {100: s.caffeineFull, 50: s.caffeineHalf, 0: s.caffeineNone};
}

Future<void> adjustConsumption(
  BuildContext context,
  String title,
  int percent,
  ValueChanged<int> onChanged,
) async {
  final s = AppLocalizations.of(context);
  final choices = _shareChoices(context);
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
            Wrap(
              spacing: 8,
              children: [
                for (final option in choices.entries)
                  ChoiceChip(
                    label: Text(option.value),
                    selected: selection == option.key,
                    onSelected: (_) => change(() => selection = option.key),
                  ),
              ],
            ),
            _PercentageSlider(
              value: selection,
              onChanged: (v) => change(() => selection = v),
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
}

class CoffeeCompositionTile extends StatelessWidget {
  const CoffeeCompositionTile({
    super.key,
    required this.robusta,
    required this.decaf,
    required this.onChanged,
  });
  final int robusta;
  final int decaf;
  final void Function(int, int) onChanged;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return ListTile(
      key: const ValueKey('coffee-composition'),
      contentPadding: EdgeInsets.zero,
      title: Text(s.caffeineBlend),
      subtitle: robusta == 0 && decaf == 0
          ? null
          : Text(
              [
                if (robusta > 0) '${s.caffeineRobusta} · $robusta%',
                if (decaf > 0) '${s.caffeineDecaf} · $decaf%',
              ].join('\n'),
            ),
      trailing: const Icon(Icons.edit_outlined),
      onTap: () async {
        var regularRobusta = robusta;
        var decaffeinated = decaf;
        final save = await showDialog<bool>(
          context: context,
          builder: (context) => StatefulBuilder(
            builder: (context, change) => AlertDialog(
              scrollable: true,
              title: Text(s.caffeineBlend),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(s.caffeineBlendHint),
                  const SizedBox(height: 16),
                  Text(s.caffeineRobusta),
                  _PercentageSlider(
                    value: regularRobusta,
                    onChanged: (v) => change(() => regularRobusta = v),
                  ),
                  Text(s.caffeineDecaf),
                  _PercentageSlider(
                    value: decaffeinated,
                    max: 99,
                    onChanged: (v) => change(() => decaffeinated = v),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(s.cancel),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: Text(s.save),
                ),
              ],
            ),
          ),
        );
        if (save == true && context.mounted) {
          onChanged(regularRobusta, decaffeinated);
        }
      },
    );
  }
}

class _PercentageSlider extends StatelessWidget {
  const _PercentageSlider({
    required this.value,
    required this.onChanged,
    this.max = 100,
  });
  final int value;
  final int max;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('$value%', style: Theme.of(context).textTheme.headlineSmall),
      Slider(
        value: value.toDouble(),
        max: max.toDouble(),
        divisions: max,
        label: '$value%',
        semanticFormatterCallback: (v) => '${v.round()}%',
        onChanged: (v) => onChanged(v.round()),
      ),
    ],
  );
}

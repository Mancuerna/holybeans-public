import 'package:flutter/material.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';

class WaterWarning extends StatelessWidget {
  const WaterWarning(this.message, {super.key, this.child});
  final String message;
  final Widget? child;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.symmetric(vertical: 6),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: colors.errorContainer,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.warning_amber_rounded,
                color: colors.onErrorContainer,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: colors.onErrorContainer),
                ),
              ),
            ],
          ),
          ?child,
        ],
      ),
    );
  }
}

class GhConflict extends StatelessWidget {
  const GhConflict(this.water, {super.key, this.onResolve});
  final WaterComposition water;
  final ValueChanged<bool>? onResolve;

  @override
  Widget build(BuildContext context) {
    if (!water.conflictingGh) return const SizedBox.shrink();
    final s = AppLocalizations.of(context);
    return WaterWarning(
      'GH ${fieldNumber(water.gh!)} · Ca + Mg → GH ${fieldNumber(water.calculatedGh!, decimals: 2)}\n${s.waterConflictHint}',
      child: onResolve == null
          ? null
          : Wrap(
              children: [
                TextButton(
                  onPressed: () => onResolve!(false),
                  child: Text(s.waterKeepGh),
                ),
                TextButton(
                  onPressed: () => onResolve!(true),
                  child: Text(s.waterKeepIons),
                ),
              ],
            ),
    );
  }
}

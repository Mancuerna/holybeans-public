import 'dart:math';

import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_dose_resolver.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

Future<DoseCompletion?> chooseFrozenForBrew(BuildContext context, DoseGap gap) {
  final portions = [...gap.portions]
    ..sort((a, b) => a.frozenDate.compareTo(b.frozenDate));
  final capacity = portions.fold(gap.fresh, (sum, p) => sum + p.remainingGrams);
  final enough = capacity + stockTolerance >= gap.needed;
  final selected = <String?, double>{};
  String weight(double grams) => '${fieldNumber(grams)} g';
  return showDialog<DoseCompletion>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, update) {
        final s = AppLocalizations.of(context);
        final left = gap.needed - selected.values.fold(0.0, (a, b) => a + b);
        final valid = selected.values.every((g) => g > 0);
        final complete = valid && left.abs() <= stockTolerance;

        Widget option(String? id, String label, double available) {
          final chosen = selected[id];
          final take = chosen ?? min(left, available);
          final enabled = enough && ((valid && !complete) || chosen != null);
          return Column(
            children: [
              CheckboxListTile(
                key: ValueKey(id == null ? 'brew-unfrozen' : 'brew-frozen-$id'),
                contentPadding: EdgeInsets.zero,
                value: chosen != null,
                title: Text(label),
                subtitle: Text(
                  enabled
                      ? '${weight(take)} / ${weight(available)}'
                      : weight(available),
                ),
                onChanged: !enabled
                    ? null
                    : (value) => update(() {
                        if (value == true) {
                          selected[id] = take;
                        } else {
                          selected.remove(id);
                        }
                      }),
              ),
              if (chosen != null)
                TextFormField(
                  key: ValueKey('brew-completion-grams-$id'),
                  initialValue: fieldNumber(chosen),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: [decimalInputFormatter],
                  decoration: InputDecoration(
                    labelText: '${s.dose} (g)',
                    errorText: chosen == 0 ? s.invalidNumber : null,
                  ),
                  onChanged: (text) => update(() {
                    final amount = parseNumber(text);
                    selected[id] =
                        amount != null &&
                            amount.isFinite &&
                            amount > 0 &&
                            amount <= available + stockTolerance &&
                            amount <= left + chosen + stockTolerance &&
                            (amount - roundStockGrams(amount)).abs() <
                                stockTolerance
                        ? amount
                        : 0;
                  }),
                ),
            ],
          );
        }

        return AlertDialog(
          key: const ValueKey('brew-choose-frozen'),
          title: Text(s.brewCompleteDose),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (gap.base > 0) Text(s.brewDoseCovered(weight(gap.base))),
                  Text(
                    complete
                        ? s.brewDoseReady
                        : s.brewChooseFrozen(weight(left)),
                  ),
                  if (!enough) Text(s.brewFrozenTooSmall),
                  if (gap.fresh > stockTolerance)
                    option(null, s.brewUnfrozen, gap.fresh),
                  for (final p in portions)
                    option(
                      p.id,
                      '${p.label} · ${switch (DateTime.tryParse(p.frozenDate)) {
                        final date? => formatRegionalDate(date, regionalLocale),
                        null => p.frozenDate,
                      }}',
                      p.remainingGrams,
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.cancel),
            ),
            if (gap.base > 0)
              TextButton(
                key: const ValueKey('brew-adjust-dose'),
                onPressed: () =>
                    Navigator.pop(context, const DoseCompletion.adjust()),
                child: Text(s.brewAdjustDose(weight(gap.base))),
              ),
            if (enough)
              FilledButton(
                key: const ValueKey('brew-complete-dose'),
                onPressed: !complete
                    ? null
                    : () => Navigator.pop(
                        context,
                        DoseCompletion(
                          fresh: selected[null] ?? 0,
                          frozen: {
                            for (final e in selected.entries) ?e.key: e.value,
                          },
                        ),
                      ),
                child: Text(s.save),
              ),
          ],
        );
      },
    ),
  );
}

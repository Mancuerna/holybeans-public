import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/caffeine/percentage_tile.dart';
import 'package:holybeans/ui/core/form_widgets.dart';

/// Keyed by local date so typing a new dose never restarts the daily query.
class BrewCaffeineNotice extends StatefulWidget {
  const BrewCaffeineNotice({
    super.key,
    required this.queries,
    required this.model,
    required this.limit,
    required this.onChanged,
  });

  final JournalQueries queries;
  final BrewFormModel model;
  final int limit;
  final ValueChanged<int> onChanged;

  @override
  State<BrewCaffeineNotice> createState() => _BrewCaffeineNoticeState();
}

class _BrewCaffeineNoticeState extends State<BrewCaffeineNotice> {
  late final date = DateUtils.dateOnly(widget.model.brewedAt);
  late final drinks = widget.queries.watchCaffeineDay(
    date,
    excludeBrewId: widget.model.existing?.id,
  );

  @override
  Widget build(BuildContext context) {
    final model = widget.model;
    final draft = model.draft;
    final coffee = model.coffees
        .where((c) => c.id == model.coffeeId)
        .firstOrNull;
    if (coffee == null || draft.consumedPercent == 0) {
      return const SizedBox.shrink();
    }
    return StreamBuilder<List<CaffeineDrink>>(
      stream: drinks,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text(AppLocalizations.of(context).dataError);
        }
        if (!snapshot.hasData) return const SizedBox.shrink();
        final day = CaffeineLog(
          snapshot.requireData,
          DateTime.now(),
        ).days[date];
        return ListenableBuilder(
          listenable: Listenable.merge([draft.dose, draft.beverage]),
          builder: (context, _) {
            final amount = Caffeine.estimate(
              dose: parseNumber(draft.dose.text),
              method: model.methodName,
              category: model.selectedMethod?.category,
              beverage: parseNumber(draft.beverage.text),
              consumedPercent: draft.consumedPercent,
              decafPercent: coffee.isDecaf ? 100 : coffee.decafPercent ?? 0,
              robustaPercent: coffee.robustaPercent ?? 0,
            );
            if (amount == null) return const SizedBox.shrink();
            return _notice(context, day, amount.mg);
          },
        );
      },
    );
  }

  Widget _notice(BuildContext context, CaffeineDay? day, double share) {
    final limit = widget.limit;
    final previous = day?.total.mg ?? 0;
    final total = previous + share;
    final excess = total - limit;
    // Ignore floating-point noise at the exact limit.
    const epsilon = 1e-8;
    if (excess < -epsilon) return const SizedBox.shrink();
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final alreadyReached = previous >= limit - epsilon;
    final color = alreadyReached
        ? theme.colorScheme.error
        : theme.brightness == Brightness.dark
        ? Colors.amber.shade300
        : Colors.orange.shade900;
    final title = alreadyReached
        ? s.caffeineAlreadyReached
        : excess > epsilon
        ? s.caffeineWouldExceed
        : s.caffeineWouldReach;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: color),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.titleSmall?.copyWith(color: color),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${caffeineMg(total)} / $limit mg · ${(total * 100 / limit).round()}%',
            ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: LinearProgressIndicator(value: 1, color: color),
            ),
            Text(
              [
                s.caffeineBrewShare(caffeineMg(share)),
                if (excess > epsilon) s.caffeineExcess(caffeineMg(excess)),
              ].join(' '),
            ),
            if ((day?.missing ?? 0) > 0) Text(s.caffeinePartial),
            TextButton.icon(
              onPressed: () => adjustConsumption(
                context,
                s.caffeineShare,
                widget.model.draft.consumedPercent,
                widget.onChanged,
              ),
              icon: const Icon(Icons.edit_outlined),
              label: Text(s.caffeineAdjustShare),
            ),
          ],
        ),
      ),
    );
  }
}

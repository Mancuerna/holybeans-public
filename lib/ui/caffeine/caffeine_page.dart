import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/caffeine/caffeine_help.dart';
import 'package:holybeans/ui/caffeine/caffeine_history.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

class CaffeinePage extends StatefulWidget {
  const CaffeinePage({
    super.key,
    required this.queries,
    required this.saveGoal,
    this.now,
  });
  final JournalQueries queries;
  final Future<void> Function(int?) saveGoal;
  final DateTime? now;

  @override
  State<CaffeinePage> createState() => _CaffeinePageState();
}

class _CaffeinePageState extends State<CaffeinePage> {
  late final goals = widget.queries.watchCaffeineGoal();
  int ahead = 0;

  Future<void> _editGoal(int? goal) async {
    final s = AppLocalizations.of(context);
    final key = GlobalKey<FormState>();
    var input = goal?.toString() ?? '';
    final result = await showDialog<int>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.caffeineGoal),
        scrollable: true,
        content: Form(
          key: key,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.caffeineGoalHint),
              const SizedBox(height: 16),
              TextFormField(
                key: const ValueKey('caffeine-goal-input'),
                initialValue: input,
                autofocus: true,
                decoration: const InputDecoration(
                  suffixText: 'mg',
                  errorMaxLines: 3,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                onChanged: (value) => input = value,
                validator: (value) {
                  final mg = int.tryParse(value ?? '') ?? 0;
                  return mg < 1 || mg > 9999 ? s.caffeineInvalid : null;
                },
              ),
            ],
          ),
        ),
        actions: [
          if (goal != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 0),
              child: Text(s.caffeineClear),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () {
              if (key.currentState!.validate()) {
                Navigator.pop(context, int.parse(input));
              }
            },
            child: Text(s.save),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      await widget.saveGoal(result == 0 ? null : result);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.saveFailed)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(s.caffeineToday),
        actions: [
          IconButton(
            tooltip: s.caffeineHow,
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => const CaffeineHelp()),
            ),
          ),
        ],
      ),
      body: CaffeineView(
        queries: widget.queries,
        now: widget.now,
        builder: (context, log, failed) {
          if (log == null) return CaffeineLoading(failed);
          final today = log.today;
          final total = today.total;
          final elapsed = Duration(minutes: ahead);
          final time = log.now.add(elapsed);
          final at = ahead == 0
              ? s.caffeineNow
              : DateUtils.isSameDay(time, log.now)
              ? formatRegionalTime(time, regionalLocale)
              : formatRegionalDateTime(time, regionalLocale);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
            children: [
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        s.caffeineIntake,
                        style: theme.textTheme.titleMedium,
                      ),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          dailyMg(today),
                          style: AppTheme.figures(
                            theme.textTheme.displayMedium,
                          ),
                        ),
                      ),
                      if (total.mg > 0)
                        Text(
                          '${s.caffeineRange} · ${total.low.floor()}–${total.high.ceil()} mg',
                        ),
                      if (today.missing > 0) Text(s.caffeinePartial),
                      const SizedBox(height: 14),
                      StreamBuilder<int?>(
                        stream: goals,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) return Text(s.dataError);
                          final goal = snapshot.data;
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (goal != null &&
                                  (today.missing == 0 || total.mg > 0))
                                LinearProgressIndicator(
                                  value: (total.mg / goal).clamp(0, 1),
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              TextButton.icon(
                                key: const ValueKey('caffeine-goal'),
                                icon: const Icon(Icons.flag_outlined),
                                onPressed: () => _editGoal(goal),
                                label: Text(
                                  goal == null
                                      ? s.caffeineSetGoal
                                      : '${s.caffeineGoal} · $goal mg',
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.caffeineRemaining,
                        style: theme.textTheme.titleMedium,
                      ),
                      Text(
                        log.missingRecent > 0 && log.remaining == 0
                            ? '$at · —'
                            : '$at · ${caffeineMg(CaffeineLog.residual(log.remaining, elapsed))}',
                        style: AppTheme.figures(theme.textTheme.headlineSmall),
                      ),
                      Slider(
                        key: const ValueKey('caffeine-projection'),
                        max: 720,
                        divisions: 48,
                        value: ahead.toDouble(),
                        semanticFormatterCallback: (v) =>
                            formatRegionalDateTime(
                              log.now.add(Duration(minutes: v.round())),
                              regionalLocale,
                            ),
                        onChanged: (v) => setState(() => ahead = v.round()),
                      ),
                      Text(
                        s.caffeineProjection,
                        style: theme.textTheme.bodySmall,
                      ),
                      if (log.missingRecent > 0) Text(s.caffeinePartial),
                    ],
                  ),
                ),
              ),
              ListTile(
                title: Text(s.caffeineHistory),
                leading: const Icon(Icons.insights_outlined),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openCaffeineHistory(
                  context,
                  widget.queries,
                  now: widget.now,
                ),
              ),
              const Divider(),
              if (today.drinks.isEmpty) Text(s.noBrews),
              for (final drink in today.drinks) CaffeineDrinkTile(drink),
            ],
          );
        },
      ),
    );
  }
}

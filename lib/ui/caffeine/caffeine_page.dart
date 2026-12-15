import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/data/preferences/caffeine_settings.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/caffeine/caffeine_chart.dart';
import 'package:holybeans/ui/caffeine/caffeine_help.dart';
import 'package:holybeans/ui/caffeine/caffeine_history.dart';
import 'package:holybeans/ui/caffeine/caffeine_simulator.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/monochrome_emoji.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

class CaffeinePage extends StatefulWidget {
  const CaffeinePage({
    super.key,
    required this.queries,
    required this.saveGoal,
    this.now,
    this.openSettings = CaffeineSettings.open,
  });
  final JournalQueries queries;
  final Future<void> Function(int?) saveGoal;
  final DateTime? now;
  final Future<CaffeineSettings> Function() openSettings;

  @override
  State<CaffeinePage> createState() => _CaffeinePageState();
}

class _CaffeinePageState extends State<CaffeinePage> {
  late final goals = widget.queries.watchCaffeineGoal();
  int bedtime = CaffeineSettings.defaultBedtime;
  bool edited = false;
  CaffeineScenario? scenario;
  final comparisonKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _loadBedtime();
  }

  Future<void> _loadBedtime() async {
    try {
      final saved = await (await widget.openSettings()).load();
      if (mounted && !edited) setState(() => bedtime = saved);
    } on Object {
      // The forecast also works with the initial time if storage is unavailable.
    }
  }

  Future<void> _editBedtime() async {
    final s = AppLocalizations.of(context);
    final choice = await showTimePicker(
      context: context,
      helpText: s.caffeineBedtime,
      initialTime: TimeOfDay(hour: bedtime ~/ 60, minute: bedtime % 60),
    );
    if (choice == null || !mounted) return;
    edited = true;
    setState(() => bedtime = choice.hour * 60 + choice.minute);
    try {
      await (await widget.openSettings()).save(bedtime);
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.saveFailed)));
      }
    }
  }

  Future<void> _simulate(CaffeineTimeline timeline) async {
    final choice = await chooseCaffeineRecipe(
      context,
      widget.queries,
      timeline,
      scenario?.percent ?? 100,
    );
    if (choice == null || !mounted) return;
    setState(() => scenario = choice);
    await WidgetsBinding.instance.endOfFrame;
    final target = comparisonKey.currentContext;
    if (target != null && target.mounted) {
      await Scrollable.ensureVisible(
        target,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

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
          final timeline = CaffeineTimeline(
            log,
            bedtime,
            extraMg: scenario?.mg ?? 0,
          );
          final colors = theme.colorScheme;
          final today = log.today;
          final total = today.total;
          final bed = timeline.bedtime;
          final bedLabel = [
            if (!DateUtils.isSameDay(log.now, bed)) s.caffeineTomorrow,
            formatRegionalTime(bed, regionalLocale),
          ].join(' · ');
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 760),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                children: [
                  _Metrics(
                    children: [
                      _Metric(
                        symbol: '☕',
                        label: s.today,
                        value: dailyMg(today),
                        color: colors.primaryContainer,
                        detail: total.mg > 0
                            ? '${total.low.floor()}–${total.high.ceil()} mg'
                            : s.caffeineIntake,
                      ),
                      _Metric(
                        symbol: '⚡',
                        label: s.caffeineNow,
                        value: remainingMg(timeline, log.now),
                        detail: s.caffeineInSystem,
                      ),
                      _Metric(
                        key: const ValueKey('caffeine-bedtime'),
                        symbol: '🌙',
                        label: s.caffeineBed,
                        value: remainingMg(timeline, bed),
                        detail: bedLabel,
                        onTap: _editBedtime,
                      ),
                      StreamBuilder<int?>(
                        stream: goals,
                        builder: (context, snapshot) {
                          if (snapshot.hasError) return Text(s.dataError);
                          final goal = snapshot.data;
                          return _Metric(
                            key: const ValueKey('caffeine-goal'),
                            symbol: '🚦',
                            label: s.caffeineGoalShort,
                            value: goal == null ? s.caffeineSet : '$goal mg',
                            onTap: () => _editGoal(goal),
                            progress:
                                goal != null &&
                                    (today.missing == 0 || total.mg > 0)
                                ? (total.mg / goal).clamp(0, 1)
                                : null,
                          );
                        },
                      ),
                    ],
                  ),
                  if (log.missingRecent > 0)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(s.caffeinePartial),
                    ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (scenario case final simulation?)
                        CaffeineComparison(
                          key: comparisonKey,
                          simulation: simulation,
                          timeline: timeline,
                          bedLabel: bedLabel,
                          onClear: () => setState(() => scenario = null),
                          onChange: () => _simulate(timeline),
                        ),
                      CaffeineChart(timeline),
                    ],
                  ),
                  if (scenario == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: FilledButton.icon(
                        key: const ValueKey('caffeine-simulate'),
                        onPressed: () => _simulate(timeline),
                        icon: const MonochromeEmoji(
                          '🔮',
                          size: 20,
                          onPrimary: true,
                        ),
                        label: Text(
                          s.caffeineWhatIf,
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      scenario == null
                          ? s.caffeineProjection
                          : s.caffeineWindow,
                      style: theme.textTheme.bodySmall,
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
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Metrics extends StatelessWidget {
  const _Metrics({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width =
          constraints.maxWidth / MediaQuery.textScalerOf(context).scale(1);
      final columns = width >= 680
          ? 4
          : width >= 280
          ? 2
          : 1;
      return Column(
        children: [
          for (var i = 0; i < children.length; i += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = 0; j < columns; j++) ...[
                    if (j != 0) const SizedBox(width: 8),
                    Expanded(child: children[i + j]),
                  ],
                ],
              ),
            ),
        ],
      );
    },
  );
}

class _Metric extends StatelessWidget {
  const _Metric({
    super.key,
    required this.symbol,
    required this.label,
    required this.value,
    this.detail,
    this.color,
    this.progress,
    this.onTap,
  });
  final String symbol;
  final String label;
  final String value;
  final String? detail;
  final Color? color;
  final double? progress;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      color: color,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  MonochromeEmoji(symbol, size: 20),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(label, style: theme.textTheme.labelLarge),
                  ),
                  if (onTap != null) const Icon(Icons.edit_outlined, size: 14),
                ],
              ),
              const SizedBox(height: 5),
              Text(
                value,
                style: AppTheme.figures(theme.textTheme.headlineSmall),
              ),
              if (detail case final text?)
                Text(text, style: theme.textTheme.bodySmall),
              if (progress case final ratio?)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: LinearProgressIndicator(
                    value: ratio,
                    color: ratio >= 1 ? theme.colorScheme.error : null,
                    minHeight: 6,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

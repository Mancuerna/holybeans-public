import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// Refresh even if the app crosses midnight with no database changes.
class CaffeineView extends StatefulWidget {
  const CaffeineView({
    super.key,
    required this.queries,
    this.now,
    required this.builder,
    this.history = false,
  });
  final JournalQueries queries;
  final DateTime? now;
  final bool history;
  final Widget Function(BuildContext, CaffeineLog?, bool) builder;

  @override
  State<CaffeineView> createState() => _CaffeineViewState();
}

class _CaffeineViewState extends State<CaffeineView>
    with WidgetsBindingObserver {
  DateTime get now => widget.now ?? DateTime.now();
  late DateTime start;
  late Stream<List<CaffeineDrink>> stream;
  Timer? timer;
  CaffeineLog? _history;

  void _subscribe() {
    _history = null;
    start = DateUtils.dateOnly(now);
    stream = widget.queries.watchCaffeine(
      since: widget.history ? null : start.subtract(CaffeineLog.window),
    );
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _subscribe();
    timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
  }

  @override
  void didUpdateWidget(CaffeineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.queries != oldWidget.queries ||
        widget.history != oldWidget.history ||
        widget.now != oldWidget.now) {
      _subscribe();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void _refresh() {
    if (widget.history && (_history?.historyCurrentAt(now) ?? false)) return;
    setState(() {
      if (!widget.history && start != DateUtils.dateOnly(now)) _subscribe();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StreamBuilder<List<CaffeineDrink>>(
    stream: stream,
    builder: (context, snapshot) {
      final log = snapshot.hasData
          ? CaffeineLog(snapshot.requireData, now)
          : null;
      if (widget.history) _history = log;
      return widget.builder(context, log, snapshot.hasError);
    },
  );
}

String caffeineMg(double mg) =>
    mg > 0 && mg < 0.5 ? '<1 mg' : '≈ ${mg.round()} mg';

String remainingMg(CaffeineTimeline timeline, DateTime at) {
  final mg = timeline.at(at);
  return timeline.log.missingRecent > 0 && mg == 0 ? '—' : caffeineMg(mg);
}

String dailyMg(CaffeineDay day) =>
    day.missing > 0 && day.total.mg == 0 ? '—' : caffeineMg(day.total.mg);

class CaffeineLoading extends StatelessWidget {
  const CaffeineLoading(this.failed, {super.key});
  final bool failed;

  @override
  Widget build(BuildContext context) => Center(
    child: failed
        ? Text(AppLocalizations.of(context).dataError)
        : const CircularProgressIndicator(),
  );
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/history_query.dart';
import 'package:holybeans/data/repositories/history_tools.dart';
import 'package:holybeans/data/repositories/journal_data.dart';

/// Search work is independent of rendering. Only one worker runs at a time;
/// typing and journal changes replace its pending request, never its result.
class HistoryViewModel extends ChangeNotifier {
  HistoryViewModel({Future<List<int>> Function(HistoryRequest)? search})
    : _search = search ?? _inBackground;

  final Future<List<int>> Function(HistoryRequest) _search;
  HistoryRequest? _request;
  HistoryRequest? _pending;
  bool _running = false;
  bool _disposed = false;
  bool busy = false;
  Object? error;
  List<Brew> visible = const [];
  List<Coffee> coffeeOptions = const [];
  List<String> grinders = const [];
  List<String> methods = const [];
  Map<String, String> waters = const {};
  List<MethodTool> toolOptions = const [];
  List<MethodTool>? _tools;
  List<BrewToolSelection>? _toolSelections;
  bool _large = false;

  // Keep the month boundaries even when the paged model evicts old cards.
  final _months = <({DateTime month, int start})>[];

  Iterable<({DateTime month, int start, int count})> get months sync* {
    for (final (i, section) in _months.indexed) {
      final end = i + 1 < _months.length ? _months[i + 1].start : length;
      yield (
        month: section.month,
        start: section.start,
        count: end - section.start,
      );
    }
  }

  @protected
  void indexMonths(List<Brew> rows, {int start = 0}) {
    if (start == 0) _months.clear();
    for (final (i, brew) in rows.indexed) {
      final date = DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs);
      final previous = _months.lastOrNull?.month;
      if (previous == null ||
          date.year != previous.year ||
          date.month != previous.month) {
        _months.add((month: DateTime(date.year, date.month), start: start + i));
      }
    }
  }

  int get length => visible.length;
  Brew? brewAt(int index) =>
      index < 0 || index >= visible.length ? null : visible[index];

  static Future<List<int>> _inBackground(HistoryRequest request) =>
      compute(selectHistory, request, debugLabel: 'history-search');

  void update(JournalData data, HistoryQuery query) {
    if (_disposed) return;
    final previous = _request;
    final sameBrews = identical(previous?.brews, data.brews);
    final sameCoffees = identical(previous?.coffees, data.coffees);
    final sameTools =
        identical(_tools, data.tools) &&
        identical(_toolSelections, data.toolSelections);
    if (sameBrews && sameCoffees && sameTools && previous?.query == query) {
      return;
    }
    _tools = data.tools;
    _toolSelections = data.toolSelections;
    final tools = HistoryTools(data.tools);
    toolOptions = data.tools;
    if (!sameCoffees) {
      coffeeOptions = data.coffees.toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    }
    if (!sameBrews) {
      waters = {
        for (final brew in data.brews)
          ?brew.waterProfileId: ?brew.waterProfileName,
      };
      grinders = {
        for (final brew in data.brews)
          if (brew.grinderName case final name? when name.trim().isNotEmpty)
            name,
      }.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      methods = {...data.brews.map((brew) => brew.methodName)}.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      _large =
          data.brews.length > 200 ||
          data.brews.fold<int>(
                0,
                (sum, brew) => sum + (brew.notes?.length ?? 0),
              ) >
              65536;
    }
    final request = (
      brews: data.brews,
      coffees: data.coffees,
      query: query,
      toolMatches: tools.matchingBrews(query.toolIds, data.toolSelections),
    );
    _request = request;
    error = null;
    if (query.text.isEmpty || !_large) {
      _pending = null;
      busy = false;
      visible = [for (final i in selectHistory(request)) data.brews[i]];
      indexMonths(visible);
      notifyListeners();
    } else {
      busy = true;
      visible = const [];
      indexMonths(visible);
      _pending = request;
      notifyListeners();
      if (!_running) unawaited(_drain());
    }
  }

  Future<void> _drain() async {
    _running = true;
    try {
      while (!_disposed && _pending != null) {
        final request = _pending!;
        _pending = null;
        try {
          final indices = await _search(request);
          if (_disposed || _request != request) continue;
          visible = [for (final i in indices) request.brews[i]];
          indexMonths(visible);
          busy = false;
          notifyListeners();
        } catch (failure, stack) {
          reportError(failure, stack);
          if (_disposed || _request != request) continue;
          error = failure;
          busy = false;
          notifyListeners();
        }
      }
    } finally {
      _running = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending = null;
    _request = null;
    super.dispose();
  }
}

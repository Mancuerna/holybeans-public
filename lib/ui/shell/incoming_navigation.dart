import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:holybeans/core/error_report.dart';

/// The launch link precedes live arrivals, even when the platform takes
/// longer to return it. Each route must finish before the next one opens.
class IncomingNavigation {
  IncomingNavigation({
    required Stream<String> arrivals,
    required Future<String?> Function() takeLaunch,
    required this.journal,
    required this.ready,
    required this.open,
  }) {
    _subscription = arrivals.listen(_enqueue, onError: reportError);
    journal.addListener(_drain);
    unawaited(_launch(takeLaunch));
  }

  final Listenable journal;
  final bool Function() ready;
  final Future<void> Function(String) open;
  late final StreamSubscription<String> _subscription;
  final _pending = Queue<String>();
  bool _launchPending = true;
  bool _opening = false;
  bool _disposed = false;

  Future<void> _launch(Future<String?> Function() takeLaunch) async {
    try {
      final text = await takeLaunch();
      if (!_disposed && text != null && text.trim().isNotEmpty) {
        _pending.addFirst(text);
      }
    } on Object catch (error, stack) {
      reportError(error, stack);
    } finally {
      _launchPending = false;
      await _drain();
    }
  }

  void _enqueue(String text) {
    if (_disposed || text.trim().isEmpty) return;
    _pending.addLast(text);
    unawaited(_drain());
  }

  Future<void> _drain() async {
    if (_launchPending || _opening || _disposed || _pending.isEmpty) return;
    _opening = true;
    try {
      while (!_disposed && _pending.isNotEmpty && ready()) {
        try {
          await open(_pending.removeFirst());
        } on Object catch (error, stack) {
          reportError(error, stack);
        }
      }
    } finally {
      _opening = false;
    }
  }

  void dispose() {
    _disposed = true;
    _pending.clear();
    journal.removeListener(_drain);
    unawaited(_subscription.cancel());
  }
}

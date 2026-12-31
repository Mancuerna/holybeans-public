import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';
import 'package:holybeans/core/diagnostics.dart';

export 'package:holybeans/core/diagnostics.dart' show ReportArea;

void installErrorReporting() {
  FlutterError.onError = (details) {
    FlutterError.presentError(details);
    reportAreaError(
      details.exception,
      details.stack ?? StackTrace.current,
      area: ReportArea.framework,
    );
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    reportAreaError(error, stack, area: ReportArea.async);
    return true;
  };
}

/// Leaves a trace of an error the app recovered from, such as a save that
/// failed and was answered with a message.
///
/// Writes one line to the device log (`adb logcat`, also in release) with
/// the error and where it was thrown, and the whole error with its [stack]
/// to the debugging tools. Without this, a `catch` that shows "could not
/// save" would lose why.
void reportError(Object error, StackTrace stack) =>
    reportAreaError(error, stack, area: ReportArea.handled);

void reportAreaError(
  Object error,
  StackTrace stack, {
  required ReportArea area,
}) {
  Diagnostics.current?.record(error, stack, area);
  final where = stack.toString().split('\n').firstOrNull?.trim() ?? '';
  debugPrint('HolyBeans recovered from: $error ($where)');
  developer.log(
    'Recovered from an error',
    name: 'holybeans',
    error: error,
    stackTrace: stack,
  );
}

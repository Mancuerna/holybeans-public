import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/core/drive_http_exception.dart';
import 'package:http/http.dart' as http;

enum ReportArea {
  startup,
  framework,
  async,
  handled,
  drive,
  piston,
  importData,
}

/// A bounded, allow-listed subset of a Dart AOT trace. Never retain the
/// exception, the original trace, absolute addresses or log output.
class Diagnostic {
  Diagnostic._(this.build, this.frames, this.area, this.kind, this.sdk);

  final String build;
  final List<int> frames;
  final ReportArea area;
  final String kind;
  final int sdk;

  static final _id = RegExp(r"build_id(?:=|: )'([a-f0-9]{32})'");
  static final _pc = RegExp(
    r'^\s*#\d+ abs [a-f0-9]+ virt 0{0,8}([a-f0-9]{1,8})\b',
    multiLine: true,
  );

  static Diagnostic? parse(
    Object error,
    StackTrace stack,
    ReportArea area,
    int sdk,
  ) {
    final trace = stack.toString();
    final build = _id.firstMatch(trace)?[1];
    if (build == null) return null;
    final frames = [
      for (final m in _pc.allMatches(trace).take(24))
        int.parse(m[1]!, radix: 16),
    ];
    if (frames.isEmpty) return null;
    final kind = switch (error) {
      TimeoutException() => 'timeout',
      FileSystemException() => 'storage',
      FormatException() => 'invalidData',
      DriveHttpException(:final status)
          when area == ReportArea.drive &&
              (status >= 100 && status < 200 ||
                  status >= 300 && status < 600) =>
        'http.$status',
      // Only emit fixed categories. A plugin's code may contain arbitrary text.
      PlatformException(:final code) when area == ReportArea.drive =>
        switch (code) {
          'network' => 'platform.network',
          'not_connected' => 'platform.not_connected',
          'busy' => 'platform.busy',
          'cancelled' => 'platform.cancelled',
          _ => 'platform',
        },
      PlatformException() => 'platform',
      SocketException() || HttpException() => 'network',
      FlutterError() => 'flutter',
      StateError() => 'state',
      RangeError() => 'range',
      ArgumentError() => 'argument',
      TypeError() => 'type',
      _ => 'unexpected',
    };
    return Diagnostic._(build, List.unmodifiable(frames), area, kind, sdk);
  }

  String payload({required bool automatic}) => jsonEncode({
    'build': build,
    'frames': frames,
    'kind': kind,
    'area': area == ReportArea.importData ? 'import' : area.name,
    'mode': automatic ? 'automatic' : 'manual',
    'sdk': sdk,
  });
}

/// Session-only history. Enabling automatic reports never uploads old entries.
/// This runs independently of the journal, including during startup recovery.
class Diagnostics {
  Diagnostics({
    required this.sdk,
    required this.saveChoice,
    required this.createClient,
    bool enabled = false,
  }) : _automatic = enabled;

  static const _channel = MethodChannel('holybeans/device');
  static Diagnostics? current;

  static Future<void> initialize() async {
    if (!kReleaseMode || !Platform.isAndroid) return;
    try {
      final config = await _channel
          .invokeMapMethod<String, Object>('diagnostics')
          .timeout(const Duration(seconds: 1));
      if (config == null) return;
      current = Diagnostics(
        sdk: config['sdk']! as int,
        enabled: config['enabled'] == true,
        saveChoice: (enabled) async {
          if (await _channel.invokeMethod<bool>('setDiagnostics', enabled) !=
              true) {
            throw StateError('Could not save diagnostics preference');
          }
        },
        createClient: http.Client.new,
      );
    } on Object {
      // Unavailable storage or platform. Startup must still work.
    }
  }

  final int sdk;
  final Future<void> Function(bool) saveChoice;
  final http.Client Function() createClient;
  final _recent = <Diagnostic>[];
  final _attempted = <String>{};
  bool _automatic;
  bool get automatic => _automatic;
  List<Diagnostic> get recent => List.unmodifiable(_recent);
  http.Client? _activeAutomatic;

  Future<bool> setAutomatic(bool value) async {
    if (!value) {
      _automatic = false;
      _activeAutomatic?.close();
    }
    try {
      await saveChoice(value);
      _automatic = value;
      return true;
    } on Object {
      return false;
    }
  }

  void clear() => _recent.clear();

  void record(Object error, StackTrace stack, ReportArea area) {
    final report = Diagnostic.parse(error, stack, area, sdk);
    if (report == null) return;
    _recent.insert(0, report);
    if (_recent.length > 10) _recent.removeLast();
    if (!_automatic || _activeAutomatic != null || _attempted.length >= 5) {
      return;
    }
    final key = '${report.area.name}/${report.kind}/${report.frames.first}';
    if (_attempted.add(key)) unawaited(_send(report, automatic: true));
  }

  Future<String?> sendManual(Diagnostic report) =>
      _send(report, automatic: false);

  Future<String?> _send(Diagnostic report, {required bool automatic}) async {
    http.Client? client;
    try {
      client = createClient();
      if (automatic) _activeAutomatic = client;
      final request =
          http.Request('POST', Uri.https('errors.jacortes.me', '/v1/report'))
            ..followRedirects = false
            ..headers['Content-Type'] = 'application/json'
            ..bodyBytes = utf8.encode(report.payload(automatic: automatic));
      final response = await client
          .send(request)
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 202) return null;
      final id = await response.stream.bytesToString().timeout(
        const Duration(seconds: 3),
      );
      return RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ? id : null;
    } on Object {
      // Never recursively report transport errors or queue background retries.
      return null;
    } finally {
      if (automatic) _activeAutomatic = null;
      client?.close();
    }
  }
}

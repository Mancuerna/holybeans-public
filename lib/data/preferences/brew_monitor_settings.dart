import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:holybeans/data/services/atomic_json_file.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

enum BrewMonitorMode { manual, rotate, onStart }

/// Display preference for this device, independent of paired scales and backups.
class BrewMonitorSettings extends ChangeNotifier {
  BrewMonitorSettings() : _json = null;
  BrewMonitorSettings._(this._json);

  final AtomicJsonFile? _json;
  BrewMonitorMode _mode = BrewMonitorMode.manual;
  BrewMonitorMode get mode => _mode;

  static Future<BrewMonitorSettings> open({File? file}) async {
    file ??= File(
      path.join(
        (await getApplicationSupportDirectory()).path,
        'brew_monitor.json',
      ),
    );
    final json = AtomicJsonFile(file);
    final settings = BrewMonitorSettings._(json);
    try {
      final name = await json.read();
      settings._mode =
          BrewMonitorMode.values
              .where((mode) => mode.name == name)
              .firstOrNull ??
          BrewMonitorMode.manual;
    } on FormatException {
      // The next selection replaces the damaged file.
    }
    return settings;
  }

  Future<void> save(BrewMonitorMode mode) async {
    await _json?.write(mode.name);
    _mode = mode;
    notifyListeners();
  }
}

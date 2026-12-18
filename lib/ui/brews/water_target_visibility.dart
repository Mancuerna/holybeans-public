import 'package:flutter/material.dart';
import 'package:holybeans/data/preferences/water_target_settings.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// One local display choice for both views of the form's weight curve.
class WaterTargetVisibility extends ChangeNotifier {
  WaterTargetVisibility({this.openSettings = WaterTargetSettings.open});

  final Future<WaterTargetSettings> Function() openSettings;
  late final Future<WaterTargetSettings> _settings = openSettings();
  bool visible = true;
  bool saving = false;
  bool _touched = false;
  bool _disposed = false;

  // Defer file access until a valid plan is shown.
  late final Future<void> loaded = _load();

  Future<void> _load() async {
    try {
      final saved = await (await _settings).load();
      if (!_disposed && !_touched && visible != saved) {
        visible = saved;
        notifyListeners();
      }
    } on Object {
      // Keep the default if local storage is unavailable.
    }
  }

  Future<void> change(BuildContext context, bool value) async {
    if (saving) return;
    _touched = true;
    visible = value;
    saving = true;
    notifyListeners();
    try {
      await (await _settings).save(value);
    } on Object {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context).waterTargetsSaveFailed),
          ),
        );
      }
    } finally {
      saving = false;
      if (!_disposed) notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

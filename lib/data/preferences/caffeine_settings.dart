import 'dart:io';

import 'package:holybeans/data/services/atomic_json_file.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Local clock time, deliberately independent of the backed-up journal.
class CaffeineSettings {
  CaffeineSettings(File file) : _json = AtomicJsonFile(file);

  final AtomicJsonFile _json;
  static const defaultBedtime = 23 * 60;

  static Future<CaffeineSettings> open() async {
    final directory = await getApplicationSupportDirectory();
    return CaffeineSettings(File(path.join(directory.path, 'caffeine.json')));
  }

  Future<int> load() async {
    try {
      final data = await _json.read();
      if (data case {'bedtime': final int minute}
          when minute >= 0 && minute < 1440) {
        return minute;
      }
    } on FormatException {
      return defaultBedtime;
    }
    return defaultBedtime;
  }

  Future<void> save(int minute) => _json.write({
    'bedtime': RangeError.checkValueInInterval(minute, 0, 1439),
  });
}

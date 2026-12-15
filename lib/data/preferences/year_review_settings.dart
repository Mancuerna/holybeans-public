import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:holybeans/data/services/atomic_json_file.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// Device-local history for the seasonal invitation on Home.
class YearReviewSettings extends ChangeNotifier {
  YearReviewSettings() : _json = null;
  YearReviewSettings._(this._json);

  final AtomicJsonFile? _json;
  final _seen = <int>{};

  static Future<YearReviewSettings> open({File? file}) async {
    file ??= File(
      path.join(
        (await getApplicationSupportDirectory()).path,
        'year_reviews.json',
      ),
    );
    final json = AtomicJsonFile(file);
    final settings = YearReviewSettings._(json);
    try {
      final years = await json.read();
      if (years is List) settings._seen.addAll(years.whereType<int>());
    } on FormatException {
      // Replace a damaged preference when the next review is viewed.
    }
    return settings;
  }

  bool hasSeen(int year) => _seen.contains(year);

  Future<void> markSeen(int year) async {
    if (!_seen.add(year)) return;
    notifyListeners();
    await _json?.write(_seen.toList());
  }
}

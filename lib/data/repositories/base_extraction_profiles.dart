import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:holybeans/domain/extraction_profile.dart';

class BaseExtractionProfiles {
  static const prefix = 'holybeans-base/';
  static Future<ExtractionProfile?> find(String id) async =>
      id.startsWith(prefix) ? (await catalog)[id] : null;

  static final Future<Map<String, ExtractionProfile>> catalog = _load();

  static Future<Map<String, ExtractionProfile>> _load() async {
    final source = await rootBundle.loadString(
      'assets/catalogs/extraction_profiles.json',
    );
    final profiles = (jsonDecode(source) as List).map(
      (json) => ExtractionProfile.decode(jsonEncode(json)),
    );
    return {for (final p in profiles) p.id: p};
  }
}

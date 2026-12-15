import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/preferences_row.dart';
import 'package:holybeans/data/preferences/share_template_settings.dart';
import 'package:holybeans/domain/brew_parameters.dart';

typedef _FormFields = ({
  Set<BrewParameter> hidden,
  Set<BrewParameter> repeated,
});

/// Independent choices for showing, repeating and sharing brew fields.
class BrewParameterSettings {
  BrewParameterSettings(this.database);

  final AppDatabase database;

  Stream<Set<BrewParameter>> watchHidden() => database.watchPreferences().map(
    (row) => _fields(row?.hiddenBrewFieldsJson).hidden,
  );

  Future<Set<BrewParameter>> loadHidden() async => (await _loadFields()).hidden;

  Stream<Set<BrewParameter>> watchRepeated() => database.watchPreferences().map(
    (row) => _fields(row?.hiddenBrewFieldsJson).repeated,
  );

  Future<Set<BrewParameter>> loadRepeated() async =>
      (await _loadFields()).repeated;

  Future<_FormFields> _loadFields() async =>
      _fields((await database.loadPreferences())?.hiddenBrewFieldsJson);

  Stream<Set<BrewParameter>> watchShared() =>
      database.watchPreferences().map((row) => _shared(row?.shareFieldsJson));

  Future<Set<BrewParameter>> loadShared() async =>
      _shared((await database.loadPreferences())?.shareFieldsJson);

  Future<void> saveHidden(Set<BrewParameter> hidden) =>
      _saveFields(hidden: hidden);

  Future<void> saveRepeated(Set<BrewParameter> repeated) =>
      _saveFields(repeated: repeated);

  Future<void> _saveFields({
    Set<BrewParameter>? hidden,
    Set<BrewParameter>? repeated,
  }) => database.writeGate.withPreferencesLock(() async {
    final current = await _loadFields();
    final json = jsonEncode({
      'hidden': [
        for (final field in hidden ?? current.hidden)
          if (field.canHide) field.name,
      ],
      'repeat': [
        for (final field in repeated ?? current.repeated)
          if (repeatableParameters.contains(field)) field.name,
      ],
    });
    await database.savePreferences(
      AppPreferencesCompanion(hiddenBrewFieldsJson: Value(json)),
    );
  });

  /// Saves the shared parameters; at least one is required.
  Future<void> saveShared(Set<BrewParameter> shared) async {
    if (!shared.any((parameter) => parameter.canShare)) {
      throw ArgumentError.value(shared, 'shared');
    }
    await ShareTemplateSettings(database).saveFields(shared);
  }

  static _FormFields _fields(String? source) {
    Object? data;
    if (source != null) {
      try {
        data = jsonDecode(source);
      } on FormatException {
        // Use the same defaults as a new journal.
      }
    }
    // A legacy list only specifies visibility. An explicit empty repeat
    // list, on the other hand, means the user unchecked every field.
    final hidden = data is Map ? data['hidden'] : data;
    final repeated = data is Map ? data['repeat'] : null;
    return (
      hidden: hidden is List
          ? decodeHiddenParameters(hidden.whereType<String>())
          : <BrewParameter>{},
      repeated: repeated is List && repeated.every((name) => name is String)
          ? {
              for (final field in repeatableParameters)
                if (repeated.contains(field.name)) field,
            }
          : defaultRepeatParameters,
    );
  }

  static Set<BrewParameter> _shared(String? source) {
    if (source == null) return {...defaultSharedParameters};
    try {
      return ShareConfiguration.decode(source).fields;
    } catch (_) {
      return {...defaultSharedParameters};
    }
  }
}

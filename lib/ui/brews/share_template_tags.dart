import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/brew_parameter_labels.dart';
import 'package:holybeans/ui/core/templates/template_tag_picker.dart';

String _tagLabel(AppLocalizations s, String tag) => switch (tag) {
  'country_flag' => s.shareTemplateCountryFlag,
  'days_from_roast' => s.daysFromRoast,
  _ => shareTemplateTags[tag]!.label(s),
};

TemplateFields brewTemplateFields(
  AppLocalizations s,
  ShareTemplateStyle style,
  Map<String, String> values,
) => (
  insertLabel: s.shareTemplateTags,
  searchHint: s.shareTemplateTagSearch,
  emptyHint: s.shareTemplateTagEmpty,
  names: {for (final key in shareTemplateTags.keys) key: _tagLabel(s, key)},
  values: values,
  groups: {
    s.shareTemplateBasics: [
      'coffee',
      'dose',
      style == ShareTemplateStyle.espresso ? 'beverage' : 'water',
      'time',
      'ratio',
      'brew_temp',
      'country_flag',
      'country',
      'notes',
    ],
    for (final group in BrewParameterGroup.values)
      group.label(s): [
        for (final entry in shareTemplateTags.entries)
          if ((entry.value?.group ?? BrewParameterGroup.coffee) == group)
            entry.key,
      ],
  },
);

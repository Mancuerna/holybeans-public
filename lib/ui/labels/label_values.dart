import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/core/templates/template_tag_picker.dart';
import 'package:intl/intl.dart';

Map<String, String> coffeeLabelValues({
  required AppLocalizations strings,
  required Coffee coffee,
  required List<CoffeeComponent> components,
  CoffeeLot? lot,
  FrozenPortion? portion,
  DateTime? now,
}) {
  if (lot != null && lot.coffeeId != coffee.id ||
      portion != null && (lot == null || portion.lotId != lot.id)) {
    throw ArgumentError('Label sources do not belong together');
  }
  final locale = regionalLocale.toString();
  final roastDate = DateTime.tryParse(lot?.roastDate ?? '');
  final roastDays = roastDate == null
      ? null
      : daysSinceRoast(roastDate, now ?? DateTime.now());
  String date(String? iso) {
    final value = iso == null ? null : DateTime.tryParse(iso);
    return value == null ? '' : DateFormat.yMd(locale).format(value);
  }

  String parts(String? Function(CoffeeComponent) pick) => {
    for (final part in components)
      if (part.coffeeId == coffee.id &&
          (pick(part)?.trim().isNotEmpty ?? false))
        pick(part)!.trim(),
  }.join(', ');
  return {
    'coffee': coffee.name,
    'bag_code': lot == null ? '' : bagCode(lot.id),
    'roaster': coffee.roaster,
    'country': parts((c) => c.country),
    'region': parts((c) => c.region),
    'farm': parts((c) => c.farm),
    'producer': parts((c) => c.producer),
    'variety': parts((c) => c.variety),
    'process': parts((c) => c.process),
    'flavor_notes': coffee.flavorProfile ?? '',
    'roast_level': coffee.roastLevel == null
        ? ''
        : roastLevelLabel(strings, coffee.roastLevel!),
    'roast_date': date(lot?.roastDate),
    'days_from_roast': roastDays?.toString() ?? '',
    'freeze_date': date(portion?.frozenDate),
    // A portion's label describes the amount originally packaged, even when
    // some of it has subsequently been consumed.
    'portion_weight': portion == null
        ? ''
        : formatGrams(portion.initialGrams, locale),
    'portion_label': portion?.label ?? '',
  };
}

Map<String, String> labelTagNames(AppLocalizations s, LabelKind kind) => {
  'coffee': s.beanName,
  'bag_code': s.bag,
  'roaster': s.roaster,
  'country': s.country,
  'region': s.region,
  'variety': s.variety,
  'process': s.process,
  'farm': s.farm,
  'producer': s.producer,
  'flavor_notes': s.flavorProfile,
  'roast_level': s.roastLevel,
  'roast_date': s.labelRoastDate,
  'days_from_roast': s.daysFromRoast,
  if (kind == LabelKind.frozen) ...{
    'freeze_date': s.labelFreezeDate,
    'portion_weight': s.labelPortionWeight,
    'portion_label': s.labelPortionCode,
  },
};

TemplateFields labelTemplateFields(
  AppLocalizations s,
  LabelKind kind,
  Map<String, String> values,
) => (
  insertLabel: s.labelFields,
  searchHint: s.labelSearchFields,
  emptyHint: s.labelNoFields,
  names: labelTagNames(s, kind),
  values: values,
  groups: {
    s.shareTemplateBasics: [
      'coffee',
      'roaster',
      if (kind == LabelKind.frozen) ...[
        'portion_label',
        'portion_weight',
        'freeze_date',
      ],
      'roast_date',
      'bag_code',
      'flavor_notes',
    ],
    s.origin: ['country', 'region', 'farm', 'producer', 'variety', 'process'],
    s.labelRoastGroup: [
      'roaster',
      'roast_level',
      'roast_date',
      'days_from_roast',
    ],
    if (kind == LabelKind.frozen)
      s.labelFreezeGroup: ['freeze_date', 'portion_weight', 'portion_label'],
  },
);

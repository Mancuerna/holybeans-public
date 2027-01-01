import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/domain/coffee_countries.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_share_text.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart' show caffeineMg;

String missingTemplateMessage(
  AppLocalizations s,
  Set<String> missing, {
  bool sample = false,
}) {
  final tags = missing.map((t) => '<$t>').join(', ');
  final message = sample
      ? s.shareTemplateSampleMissing(tags)
      : s.shareTemplateMissing(tags);
  return missing.contains('water')
      ? '$message ${s.shareTemplateWaterHint}'
      : message;
}

Map<String, String> shareTemplateValues({
  required AppLocalizations strings,
  required Coffee coffee,
  required Brew brew,
  required List<CoffeeComponent> components,
  CoffeeLot? lot,
  double? cost,
  BrewMethod? method,
  List<String> toolNames = const [],
  String? dateLocaleName,
}) {
  final roastDate =
      lot != null &&
          lot.id == brew.lotId &&
          lot.coffeeId == coffee.id &&
          brew.coffeeId == coffee.id
      ? DateTime.tryParse(lot.roastDate ?? '')
      : null;
  final roastDays = roastDate == null
      ? null
      : daysSinceRoast(
          roastDate,
          DateTime.fromMillisecondsSinceEpoch(brew.brewedAtMs),
        );
  // Share the whole brew, independently of the portion logged as consumed.
  final caffeine = Caffeine.estimate(
    dose: brew.doseGrams,
    method: method?.name ?? brew.methodName,
    category: method?.category,
    beverage: brew.beverageGrams,
    decafPercent: coffee.isDecaf ? 100 : coffee.decafPercent ?? 0,
    robustaPercent: coffee.robustaPercent ?? 0,
  );
  return {
    for (final entry in shareTemplateTags.entries)
      entry.key: switch (entry.key) {
        'days_from_roast' => roastDays?.toString() ?? '',
        'country_flag' => shareTemplateCountryFlags(
          components.map((c) => c.country),
        ),
        'caffeine' => caffeine == null ? '' : caffeineMg(caffeine.mg),
        _ => BrewShareText.buildSections(
          strings: strings,
          coffee: coffee,
          components: components,
          brew: brew,
          cost: cost,
          method: method,
          toolNames: toolNames,
          fields: {entry.value!},
          dateLocaleName: dateLocaleName,
        ).expand((rows) => rows).map((row) => row.$2).join(', '),
      },
  };
}

/// Values for showing a template filled in before any brew is chosen: an
/// example brew of [style] with every field a brew of that style records,
/// written exactly as a real brew's would be.
Map<String, String> sampleShareTemplateValues(
  AppLocalizations s,
  ShareTemplateStyle style,
) {
  final espresso = style == ShareTemplateStyle.espresso;
  final now = DateTime.now().millisecondsSinceEpoch;
  final brewDate = DateTime.fromMillisecondsSinceEpoch(now);
  final roastDate = DateTime(brewDate.year, brewDate.month, brewDate.day - 14);
  final lot = CoffeeLot(
    id: 'sample-lot',
    coffeeId: 'sample',
    roastDate: roastDate.toIso8601String().split('T').first,
    createdAtMs: now,
    updatedAtMs: now,
  );
  final coffee = Coffee(
    id: 'sample',
    name: s.shareTemplateSampleCoffee,
    roaster: s.shareTemplateSampleRoaster,
    roastLevel: espresso ? 'medium' : 'light',
    flavorProfile: s.shareTemplateSampleFlavor,
    isFavorite: false,
    isDecaf: false,
    createdAtMs: now,
    updatedAtMs: now,
  );
  final component = CoffeeComponent(
    id: 'sample',
    coffeeId: 'sample',
    position: 0,
    country: coffeeCountryFor('CO')!.nameFor(s.localeName),
    region: 'Huila',
    farm: s.shareTemplateSampleFarm,
    producer: s.shareTemplateSampleProducer,
    variety: 'Caturra',
    process: s.shareTemplateSampleProcess,
    altitudeMeters: 1700,
    altitudeMaxMeters: 1900,
    harvest: '2025',
  );
  final pours = BrewPours(
    bloomCount: 1,
    pourCount: 2,
    phases: const [
      BrewPourPhase(
        kind: BrewPourKind.bloom,
        number: 1,
        waterGrams: 50,
        durationSeconds: 10,
        restSeconds: 35,
      ),
      BrewPourPhase(
        kind: BrewPourKind.pour,
        number: 1,
        waterGrams: 120,
        durationSeconds: 20,
      ),
      BrewPourPhase(
        kind: BrewPourKind.pour,
        number: 2,
        waterGrams: 118,
        durationSeconds: 25,
      ),
    ],
  );
  final brew = Brew(
    recipientIsPortafilter: false,
    id: 'sample',
    coffeeId: 'sample',
    lotId: lot.id,
    isPreGround: false,
    methodName: espresso ? s.styleEspresso : 'V60',
    grinderName: s.shareTemplateSampleGrinder,
    grindSetting: espresso ? '2.5' : '24',
    grindRpm: espresso ? 1200 : 900,
    feederRpm: 60,
    doseGrams: 18,
    waterGrams: espresso ? null : 288,
    beverageGrams: espresso ? 36 : 252,
    timeSeconds: espresso ? 28 : 180,
    temperatureC: 93,
    tdsPercent: espresso ? 9.5 : 1.35,
    bypassGrams: espresso ? 80 : 30,
    pressureBar: espresso ? 9 : null,
    preinfusionSeconds: espresso ? 6 : null,
    firstDripSeconds: espresso ? 8 : null,
    profileName: espresso ? s.shareTemplateSampleProfile : null,
    bloomCount: espresso ? null : pours.bloomCount,
    bloomSeconds: espresso ? null : 45,
    pourCount: espresso ? null : pours.pourCount,
    pourPhasesJson: espresso ? null : pours.phasesJson,
    waterProfileName: s.shareTemplateSampleWater,
    rating: 8,
    notes: s.shareTemplateSampleNotes,
    isFavorite: false,
    brewedAtMs: now,
    createdAtMs: now,
    updatedAtMs: now,
  );
  return shareTemplateValues(
    strings: s,
    coffee: coffee,
    brew: brew,
    lot: lot,
    components: [component],
    cost: espresso ? 0.9 : 0.85,
    toolNames: [
      espresso ? s.shareTemplateSampleBasket : s.shareTemplateSamplePaper,
    ],
  );
}

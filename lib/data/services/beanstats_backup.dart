import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:holybeans/data/services/beanconqueror_sources.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';
import 'package:holybeans/domain/beanconqueror/bq_values.dart';
import 'package:holybeans/domain/cafe_journal.dart';
import 'package:holybeans/domain/fingerprint.dart';
import 'package:holybeans/domain/flavor_notes.dart';
import 'package:holybeans/domain/https_link.dart';
import 'package:holybeans/domain/shot_curve.dart';

typedef _Row = Map<String, dynamic>;

/// Embedded attachments travel with the preview and are stored only on confirmation.
class BeanstatsBackup implements BqExtraFiles {
  BeanstatsBackup(this.plan, this.images, this.recordings);
  final BqImportPlan plan;
  final Map<String, Uint8List> images;
  final Map<String, ShotCurve> recordings;
  @override
  late final Set<String> names = {...images.keys, ...recordings.keys};
  @override
  Future<Map<String, Uint8List>> files(Set<String> wanted) async => {
    for (final key in wanted) key: ?images[key],
  };
  @override
  Future<Map<String, ShotCurve>> curves(
    Set<String> wanted, {
    BqProgress? onProgress,
  }) async => {for (final key in wanted) key: ?recordings[key]};

  static BeanstatsBackup read((Uint8List, BqJournal, DateTime) input) {
    final (bytes, journal, now) = input;
    final json = jsonDecode(utf8.decode(bytes));
    if (json is! _Row ||
        json['metadata'] is! _Row ||
        json['metadata']['backupVersion'] != '1.0' ||
        ![
          'beans',
          'homeBrews',
          'equipment',
          'brewMethods',
          'waterProfiles',
          'roasters',
          'freezeEntries',
          'cafeBrews',
        ].any(json.containsKey)) {
      throw const FormatException('Expected a Beanstats 1.0 backup');
    }
    return _Planner(json, journal, now).build();
  }
}

class _Planner {
  _Planner(this.json, this.journal, this.now);
  final _Row json;
  final BqJournal journal;
  final DateTime now;
  final images = <String, Uint8List>{};
  final recordings = <String, ShotCurve>{};
  final skipped = <String, int>{};
  final warnings = <BqWarning, int>{};
  final updates = <PlannedUpdate>[];
  final changedCoffees = <PlannedChange<PlannedCoffee>>[];
  final changedBrews = <PlannedChange<PlannedBrew>>[];
  int conflicts = 0;
  final aliases = <(BqOrigin, String, int)>[];
  int skippedCafeBrews = 0;
  late final labels = {...journal.frozenLabels};
  late final beans = rows('beans');
  late final brews = rows('homeBrews');
  late final equipment = rows('equipment');
  late final methods = rows('brewMethods');
  late final waters = rows('waterProfiles');
  late final freezes = rows('freezeEntries');
  final used = <String, double>{};
  final archive = <String, int?>{};
  final methodTools = <String, Set<String>>{};
  final styles = <String, String>{};

  Map<String, _Row> rows(String key) {
    final value = json[key] ?? const <Object?>[];
    if (value is! List) throw FormatException('Invalid $key');
    final result = <String, _Row>{};
    for (final row in value) {
      if (row is! _Row ||
          bqText(row['uuid']) == null ||
          result.containsKey(row['uuid'])) {
        throw FormatException('Invalid or repeated UUID in $key');
      }
      result[row['uuid'] as String] = row;
    }
    return result;
  }

  BqOrigin origin(String kind, _Row row) =>
      BqOrigin(kind, row['uuid'] as String, jsonEncode(row));
  bool skip(String kind, String id) {
    if (!journal.wasImported(kind, id)) return false;
    skipped.update(kind, (n) => n + 1, ifAbsent: () => 1);
    return true;
  }

  void warn(BqWarning w) => warnings.update(w, (n) => n + 1, ifAbsent: () => 1);
  int? ms(Object? value) =>
      DateTime.tryParse(bqText(value) ?? '')?.millisecondsSinceEpoch;
  String name(_Row row, [int limit = 120]) {
    final text = bqText(row['name']) ?? 'Beanstats';
    return text.substring(0, math.min(limit, text.length));
  }

  List<String> photos(_Row row) {
    final encoded = row.remove('imageBase64');
    if (encoded is! String || encoded.isEmpty) return [];
    final bytes = base64Decode(encoded);
    final file = '${row['uuid']}-${fnv1a64(bytes).toRadixString(16)}.jpg';
    images[file] = bytes;
    row['imageFile'] = file;
    return [file];
  }

  void addRecord<T>(
    BqOrigin source,
    T planned,
    List<T> added,
    List<PlannedChange<T>> changes,
    List<String> photos, [
    String? curve,
    String? previousId,
  ]) {
    var id = journal.imported[source.kind]?[source.externalId];
    if (id == null) {
      final previous =
          journal.beanconquerorOrigins[source.kind]?[previousId?.toLowerCase()];
      if (previous == null) {
        added.add(planned);
        return;
      }
      id = previous.$1;
      aliases.add((source, id, previous.$2));
    } else if (journal.changed(
      source.kind,
      source.externalId,
      source.rawJson,
    )) {
      if (!journal.editedHere.contains(id)) {
        changes.add(PlannedChange(id, planned));
        return;
      }
      conflicts++;
    }
    skip(source.kind, source.externalId);
    final missing = journal.withPhotos.contains(id) ? <String>[] : photos;
    final missingCurve = journal.withCurves.contains(id) ? null : curve;
    if (missing.isNotEmpty || missingCurve != null) {
      updates.add(
        PlannedUpdate(
          kind: source.kind,
          externalId: source.externalId,
          photos: missing,
          flowProfile: missingCurve,
        ),
      );
    }
  }

  List<String> gear(_Row row) => switch (row['equipmentUuids']) {
    final List<Object?> ids => ids.whereType<String>().toList(),
    _ => [],
  };
  bool brewer(_Row? r) =>
      r?['type'] == 'Brewer' || r?['type'] == 'Espresso Machine';
  String? methodOf(_Row brew) =>
      bqText(brew['brewMethodUuid']) ??
      gear(brew).where((id) => brewer(equipment[id])).firstOrNull;
  String? category(Object? style) => switch (style) {
    'Espresso' => 'espresso',
    'Filter' => 'pourover',
    _ => null,
  };

  void indexBrews() {
    for (final brew in brews.values) {
      final bean = bqText(brew['beanUuid']);
      if (bean != null) {
        used.update(
          bean,
          (n) => n + (bqPositive(brew['coffeeWeightGrams']) ?? 0),
          ifAbsent: () => bqPositive(brew['coffeeWeightGrams']) ?? 0,
        );
      }
      final method = methodOf(brew);
      if (method != null) {
        methodTools.putIfAbsent(method, () => {}).addAll(gear(brew));
        if (category(brew['brewingStyle']) case final style?) {
          styles[method] = style;
        }
      }
    }
  }

  (List<PlannedMethod>, List<PlannedGrinder>, List<PlannedTool>)
  planEquipment() {
    final plannedMethods = <PlannedMethod>[];
    final grinders = <PlannedGrinder>[];
    final tools = <PlannedTool>[];
    for (final entry in equipment.entries) {
      final row = entry.value;
      if (brewer(row)) continue;
      final grinder = row['type'] == 'Grinder';
      final kind = grinder ? BqKind.mill : BqKind.tool;
      if (skip(kind, entry.key)) continue;
      final n = name(row);
      if (grinder) {
        grinders.add(
          PlannedGrinder(
            origin: origin(kind, row),
            name: n,
            notes: bqText(row['notes']),
            archived: row['isArchived'] == true,
            reuseId: journal.grindersByName[n.toLowerCase()],
          ),
        );
      } else {
        tools.add(
          PlannedTool(
            origin: origin(kind, row),
            name: n,
            archived: row['isArchived'] == true,
          ),
        );
      }
    }
    for (final r in [...equipment.values.where(brewer), ...methods.values]) {
      final id = r['uuid'] as String;
      if (skip(BqKind.preparation, id)) continue;
      final n = name(r);
      final instructions = <String>[
        ?bqText(r['notes']),
        if (r['recipeSteps'] case final List<Object?> steps)
          for (final step in steps.whereType<_Row>())
            [
              if (step['timeSeconds'] != null) '${step['timeSeconds']} s',
              if (step['targetWeightGrams'] != null)
                '${step['targetWeightGrams']} g',
              ?bqText(step['stepDescription']),
            ].join(' · '),
      ];
      plannedMethods.add(
        PlannedMethod(
          origin: origin(BqKind.preparation, r),
          name: n,
          category:
              styles[id] ??
              (r['type'] == 'Espresso Machine' ? 'espresso' : null),
          notes: bqText(instructions.join('\n')),
          archived: r['isArchived'] == true,
          linkedTools: {...gear(r), ...?methodTools[id]}.toList(),
          reuseId: journal.methodsByName[n.toLowerCase()],
        ),
      );
    }
    return (plannedMethods, grinders, tools);
  }

  List<PlannedCoffee> planCoffees() {
    final coffees = <PlannedCoffee>[];
    for (final entry in beans.entries) {
      final row = entry.value;
      final id = entry.key;
      final created = ms(row['createdAt']);
      if (created == null) warn(BqWarning.missingDate);
      archive[id] = row['isArchived'] == true
          ? ms(row['archivedDate']) ?? created ?? now.millisecondsSinceEpoch
          : null;
      final frozen = freezes.values.where((r) => r['beanUuid'] == id).toList();
      final stock = bqPositive(row['initialWeightGrams']);
      final frozenGrams = frozen.fold(
        0.0,
        (n, r) => n + (bqPositive(r['remainingFrozenGrams']) ?? 0),
      );
      final left = stock == null
          ? null
          : ((stock - (used[id] ?? 0) - frozenGrams) * 10).round() / 10;
      final files = photos(row);
      final source = origin(BqKind.bean, {...row, 'freezeEntries': frozen});
      final coffee = PlannedCoffee(
        origin: source,
        name: name(row, 200),
        roaster: bqText(row['roaster']) ?? '',
        createdAtMs: created ?? now.millisecondsSinceEpoch,
        archivedAtMs: archive[id],
        notes: bqText(row['personalNotes']),
        paidPriceCents: switch (bqPositive(row['priceAmount'])) {
          final v? => (v * 100).round(),
          null => null,
        },
        rating: bqRating(row['rating'], 5),
        flavorProfile: switch (bqText(row['tastingNotes'])) {
          final v? => normalizeFlavorNotes(v),
          null => null,
        },
        isDecaf: row['isDecaf'] == true,
        shopUrl: httpsLink(bqText(row['url'])),
        roastLevel: switch (row['roastLevel']) {
          'Ultra-Light' => 'ultra_light',
          'Light' || 'Medium-Light' => 'light',
          'Medium' => 'medium',
          'Dark' || 'Medium-Dark' => 'dark',
          _ => null,
        },
        components: [
          if (row['varieties'] case final List<Object?> varieties)
            for (final v in varieties.whereType<_Row>())
              PlannedComponent(
                country: bqText(v['originCountry']),
                region: bqText(v['originRegion']),
                producer: bqText(v['farmer']),
                variety: bqText(v['name']),
                process: bqText(v['processMethod']),
                altitudeMeters: bqAltitude(v['elevation']),
                altitudeMaxMeters: bqAltitudeMax(v['elevation']),
              ),
        ],
        lot: PlannedLot(
          initialGrams: stock,
          remainingGrams: archive[id] != null
              ? 0
              : left == null
              ? null
              : math.max(0, left),
          overdrawGrams: left != null && left < 0 ? -left : null,
          roastDate: bqLocalDate(row['roastDate']),
          purchaseDate: bqLocalDate(row['purchaseDate']),
        ),
        portions: [
          if (!journal.wasImported(BqKind.bean, id))
            for (final r in frozen) portion(r),
        ],
        photos: journal.withPhotos.contains(journal.imported[BqKind.bean]?[id])
            ? []
            : files,
      );
      addRecord(
        source,
        coffee,
        coffees,
        changedCoffees,
        files,
        null,
        bqText(row['externalId']),
      );
    }
    return coffees;
  }

  List<PlannedBrew> planBrews() {
    final plannedBrews = <PlannedBrew>[];
    for (final r in brews.values) {
      final bean = bqText(r['beanUuid']);
      if (bean == null ||
          !(beans.containsKey(bean) ||
              journal.wasImported(BqKind.bean, bean))) {
        warn(BqWarning.brewWithoutBean);
        continue;
      }
      final date = ms(r['timestamp']);
      if (date == null) {
        warn(BqWarning.missingDate);
        continue;
      }
      final method = methodOf(r);
      final grinder = gear(r)
          .where((id) => equipment[id]?['type'] == 'Grinder')
          .firstOrNull;
      final water = bqText(r['waterProfileUuid']);
      final files = photos(r);
      final curve = _curve(r['flowData']);
      final curveName = curve == null ? null : '${r['uuid']}.json';
      if (curve != null && curveName != null) recordings[curveName] = curve;
      final source = origin(BqKind.brew, r);
      final brew = PlannedBrew(
        origin: source,
        beanId: bean,
        methodName:
            bqText(r['brewMethodNameSnapshot']) ??
            bqText(methods[method]?['name']) ??
            bqText(equipment[method]?['name']) ??
            bqText(r['brewingStyle']) ??
            'Beanstats',
        flowProfile: curveName,
        pressureBar: bqPositive(r['pressureBars']),
        preparationId: method,
        millId: grinder,
        waterId: water,
        toolIds: gear(r),
        grinderName: bqText(equipment[grinder]?['name']),
        waterName:
            bqText(r['waterProfileNameSnapshot']) ??
            bqText(waters[water]?['name']),
        brewedAtMs: date,
        archivedAtMs: archive[bean],
        grindSetting: bqText(r['grindSize']),
        doseGrams:
            bqPositive(r['coffeeGroundWeightGrams']) ??
            bqPositive(r['coffeeWeightGrams']),
        waterGrams: bqPositive(r['waterWeightGrams']),
        beverageGrams: bqPositive(r['yieldWeightGrams']),
        timeSeconds: bqSeconds(r['brewTimeSeconds']),
        temperatureC: bqPositive(r['waterTemperatureCelsius']),
        bloomSeconds: bqSeconds(r['bloomTimeSeconds']),
        preinfusionSeconds: bqSeconds(r['preInfusionTimeSeconds']),
        tdsPercent: bqPositive(r['tds']),
        rating: bqRating(r['rating'], 5),
        notes: bqText(r['notes']),
        photos:
            journal.withPhotos.contains(
              journal.imported[BqKind.brew]?[source.externalId],
            )
            ? []
            : files,
      );
      addRecord(
        source,
        brew,
        plannedBrews,
        changedBrews,
        files,
        curveName,
        bqText(r['externalId']),
      );
    }
    return plannedBrews;
  }

  List<(BqOrigin, CafeDrinkInput)> planCafeDrinks() {
    final drinks = <(BqOrigin, CafeDrinkInput)>[];
    for (final row in rows('cafeBrews').values) {
      if (skip('cafeDrink', row['uuid'] as String)) continue;
      final cafe = row['cafe'];
      final venue =
          bqText(row['cafeName']) ??
          (cafe is _Row ? bqText(cafe['name']) : bqText(cafe));
      final type = bqText(row['coffeeStyle']) ?? bqText(row['drinkType']);
      final date = DateTime.tryParse(bqText(row['timestamp']) ?? '');
      if (venue == null || type == null || date == null) {
        skippedCafeBrews++;
        continue;
      }
      final files = photos(row);
      final drink = CafeDrinkInput(
        cafe: CafeInput(
          name: venue,
          sourceKey: 'beanstats:${venue.toLowerCase()}',
          sourceUrl: httpsLink(bqText(row['cafeUrl'])),
        ),
        drinkType: type,
        drankAt: date,
        coffeeName: bqText(row['coffeeName']),
        roaster: bqText(row['roaster']),
        notes: bqText(row['notes']),
        rating: bqRating(row['rating'], 5),
        photos: files,
      );
      drinks.add((origin('cafeDrink', row), drink));
    }
    return drinks;
  }

  BeanstatsBackup build() {
    indexBrews();
    final (plannedMethods, grinders, tools) = planEquipment();
    final coffees = planCoffees();
    final plannedBrews = planBrews();
    return BeanstatsBackup(
      BqImportPlan(
        methods: plannedMethods,
        tools: tools,
        grinders: grinders,
        roasters: [
          for (final e in rows('roasters').entries)
            if (!skip('roaster', e.key))
              (origin('roaster', e.value), name(e.value, 200)),
        ],
        waters: [
          for (final e in waters.entries)
            if (!skip(BqKind.water, e.key)) water(e.value),
        ],
        coffees: coffees,
        brews: plannedBrews,
        skipped: skipped,
        warnings: warnings,
        updates: updates,
        changedCoffees: changedCoffees,
        changedBrews: changedBrews,
        conflicts: conflicts,
        cafeDrinks: planCafeDrinks(),
        skippedCafeBrews: skippedCafeBrews,
        aliases: aliases,
      ),
      images,
      recordings,
    );
  }

  PlannedPortion portion(_Row r) {
    final base = bqText(r['tag']) ?? 'BS';
    var label = base.substring(0, math.min(12, base.length));
    var index = 2;
    while (!labels.add(label)) {
      final suffix = '-${index++}';
      label =
          base.substring(0, math.min(12 - suffix.length, base.length)) + suffix;
    }
    final date = bqLocalDate(r['freezeDate']);
    if (date == null) throw const FormatException('Missing freeze date');
    return PlannedPortion(
      label: label,
      frozenDate: date,
      grams: bqPositive(r['remainingFrozenGrams']) ?? 0,
      initialGrams: bqPositive(r['originalWeightGrams']),
      thawedAtMs: ms(r['thawedAt']),
      notes: bqText(r['notes']),
      container: switch (r['containerType']) {
        'Original Bag' => 'original_bag',
        'Vacuum Bag' => 'vacuum_bag',
        'Ziploc Bag' => 'zip_bag',
        'Jar' => 'jar',
        'Tube' => 'tube',
        _ => 'other',
      },
    );
  }

  PlannedWater water(_Row r) => PlannedWater(
    origin: origin(BqKind.water, r),
    name: name(r),
    reuseId: journal.watersByName[name(r).toLowerCase()],
    archived: r['isArchived'] == true,
    notes: bqText(r['notes']),
    ghPpm: bqPositive(r['generalHardness']),
    khPpm: bqPositive(r['totalAlkalinity']),
    tdsPpm: bqPositive(r['tds']),
    calciumPpm: bqPositive(r['calcium']),
    magnesiumPpm: bqPositive(r['magnesium']),
    sodiumPpm: bqPositive(r['sodium']),
    potassiumPpm: bqPositive(r['potassium']),
    chloridePpm: bqPositive(r['chloride']),
    sulfatePpm: bqPositive(r['sulfate']),
    bicarbonatePpm: bqPositive(r['bicarbonate']),
  );
}

/// Beanstats' one-second export curves use grams and hundredths of a bar.
ShotCurve? _curve(Object? data) {
  if (data is! _Row) return null;
  List<double> samples(Object? value, double divisor) =>
      value is List<Object?> && value.every((v) => v is num)
      ? [for (final n in value.cast<num>()) n / divisor]
      : [];
  final weight = samples(data['weightCurve'], 1);
  final pressure = samples(data['pressureCurve'], 100);
  if (weight.isNotEmpty &&
      pressure.isNotEmpty &&
      weight.length != pressure.length) {
    return null;
  }
  final length = math.max(weight.length, pressure.length);
  if (length == 0) return null;
  return ShotCurve(
    timesMs: [for (var i = 0; i < length; i++) i * 1000],
    weight: weight,
    pressure: pressure,
    flow: const [],
  );
}

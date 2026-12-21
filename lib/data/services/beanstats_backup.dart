import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:holybeans/data/services/beanconqueror_sources.dart';
import 'package:holybeans/data/services/beanstats_json_reader.dart';
import 'package:holybeans/domain/beanconqueror/bq_import_plan.dart';
import 'package:holybeans/domain/beanconqueror/bq_values.dart';
import 'package:holybeans/domain/cafe_journal.dart';
import 'package:holybeans/domain/fingerprint.dart';
import 'package:holybeans/domain/flavor_notes.dart';
import 'package:holybeans/domain/https_link.dart';
import 'package:holybeans/domain/shot_curve.dart';

typedef _Row = Map<String, dynamic>;

/// Temporary attachments live alongside the picked document until the preview closes.
class BeanstatsBackup implements BqExtraFiles {
  BeanstatsBackup(this.plan, this._images, this._recordings);
  final BqImportPlan plan;
  final Map<String, File> _images;
  final Map<String, File> _recordings;
  @override
  late final Set<String> names = {..._images.keys, ..._recordings.keys};
  @override
  Future<Map<String, Uint8List>> files(Set<String> wanted) async => {
    for (final key in wanted)
      if (_images[key] case final file?) key: await file.readAsBytes(),
  };

  Future<ShotCurve?> readCurve(String name) async {
    final file = _recordings[name];
    return file == null ? null : ShotCurve.fromJson(await file.readAsString());
  }

  @override
  Future<Map<String, ShotCurve>> curves(
    Set<String> wanted, {
    BqProgress? onProgress,
  }) async => {for (final name in wanted) name: ?await readCurve(name)};

  /// Runs in a worker isolate. The caller owns a private temporary directory.
  static BeanstatsBackup read((File, Directory, BqJournal, DateTime) input) {
    final (file, directory, journal, now) = input;
    final planner = _Planner(directory, journal, now);
    readBeanstatsJson(
      file,
      property: (key, value) {
        if (key == 'metadata' || _collections.contains(key)) {
          planner.json[key] = value;
        }
      },
      beginArray: (key) {
        if (key == 'metadata' || _collections.contains(key)) {
          planner.json[key] = <Object?>[];
        }
      },
      element: planner.addElement,
    );
    final metadata = planner.json['metadata'];
    if (metadata is! _Row ||
        metadata['backupVersion'] != '1.0' ||
        !_collections.any(planner.json.containsKey)) {
      throw const FormatException('Expected a Beanstats 1.0 backup');
    }
    return planner.build();
  }
}

const _collections = {
  'beans',
  'homeBrews',
  'equipment',
  'brewMethods',
  'waterProfiles',
  'roasters',
  'freezeEntries',
  'cafeBrews',
};

/// Preserve the original payload and its fingerprint for older imports,
/// without holding every flow sample in the preview.
class _StoredOrigin extends BqOrigin {
  _StoredOrigin(String kind, String id, this.file) : super(kind, id, '');
  final File file;
  @override
  String get rawJson => file.readAsStringSync();
}

class _Planner {
  _Planner(this.directory, this.journal, this.now);
  final Directory directory;
  final json = <String, dynamic>{};
  final BqJournal journal;
  final DateTime now;
  final images = <String, File>{};
  final recordings = <String, File>{};
  final _origins = Map<_Row, File>.identity();
  final _photos = Map<_Row, String>.identity();
  final _curves = Map<_Row, String>.identity();
  int _serial = 0;
  File _nextFile() => File('${directory.path}/part-${_serial++}');

  void addElement(String key, Object? value) {
    if (!_collections.contains(key)) return;
    if (value is! _Row || value['uuid'] is! String) {
      throw FormatException('Invalid record in $key');
    }
    final row = value;
    (json[key] as List).add(row);
    final id = row['uuid'] as String;
    if (key == 'beans') {
      row.remove('_holyBeansSync');
      row.remove('_holyBeansUsed');
      row.remove('imageFile');
    }
    if (key == 'beans' || key == 'homeBrews' || key == 'cafeBrews') {
      final encoded = row.remove('imageBase64');
      if (encoded is String && encoded.isNotEmpty) {
        final bytes = base64Decode(encoded);
        final name = '$id-${fnv1a64(bytes).toRadixString(16)}.jpg';
        images[name] = _nextFile()..writeAsBytesSync(bytes);
        row['imageFile'] = name;
        _photos[row] = name;
      }
    }
    if (key == 'homeBrews' &&
        (row['flowData'] != null || row['weightSamples'] != null)) {
      final curve =
          _curve(row['flowData']) ?? _sampledCurve(row['weightSamples']);
      if (curve != null) {
        final name = '$id.json';
        recordings[name] = _nextFile()..writeAsStringSync(curve.toJson());
        _curves[row] = name;
      }
      _origins[row] = _nextFile()..writeAsStringSync(jsonEncode(row));
      row.remove('flowData');
      row.remove('weightSamples');
    } else if (row.containsKey('imageBase64') && key != 'freezeEntries') {
      _origins[row] = _nextFile()..writeAsStringSync(jsonEncode(row));
      row.remove('imageBase64');
    }
  }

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

  BqOrigin origin(String kind, _Row row) => switch (_origins[row]) {
    final file? => _StoredOrigin(kind, row['uuid'] as String, file),
    null => BqOrigin(kind, row['uuid'] as String, jsonEncode(row)),
  };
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

  List<String> photos(_Row row) => [?_photos[row]];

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
        final dose =
            bqPositive(brew['coffeeWeightGrams']) ??
            bqPositive(brew['coffeeGroundWeightGrams']) ??
            0;
        used[bean] = (used[bean] ?? 0) + dose;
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
      final localId = journal.imported[BqKind.bean]?[id];
      final previous = journal.beanstats[localId];
      // An omitted collection in a partial backup is not an empty collection.
      final frozen = !json.containsKey('freezeEntries') && previous != null
          ? (previous.source['freezeEntries'] as List<Object?>? ?? [])
                .whereType<_Row>()
                .toList()
          : freezes.values.where((r) => r['beanUuid'] == id).toList();
      final stock =
          bqPositive(row['initialWeightGrams']) ??
          bqPositive(previous?.source['initialWeightGrams']);
      final consumed = !json.containsKey('homeBrews') && previous != null
          ? previous.source['_holyBeansUsed'] as num?
          : used[id] ?? 0;
      final frozenGrams = frozen.fold(
        0.0,
        (n, r) => n + (bqPositive(r['remainingFrozenGrams']) ?? 0),
      );
      final left = stock == null || consumed == null
          ? null
          : ((stock - consumed - frozenGrams) * 10).round() / 10;
      final files = photos(row);
      final payload = <String, dynamic>{
        ...row,
        'initialWeightGrams': ?stock,
        if (files.isEmpty && previous?.source['imageFile'] != null)
          'imageFile': previous!.source['imageFile'],
        'freezeEntries': frozen,
        '_holyBeansUsed': consumed,
      };
      final source = origin(BqKind.bean, payload);
      // Archiving removes a bag from inventory without consuming its balance.
      final remaining = left == null ? null : math.max(0.0, left);
      final change = previous?.compare(
        payload,
        remaining,
        hasPhoto: files.isNotEmpty,
      );
      if (change != null &&
          change.automatic.isEmpty &&
          change.conflicts.isEmpty) {
        skip(BqKind.bean, id);
        continue;
      }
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
          remainingGrams: remaining,
          overdrawGrams: left != null && left < 0 ? -left : null,
          roastDate: bqLocalDate(row['roastDate']),
          purchaseDate: bqLocalDate(row['purchaseDate']),
        ),
        portions: [
          if (localId == null ||
              change?.automatic.contains(BeanstatsField.stock) == true ||
              change?.conflicts.contains(BeanstatsField.stock) == true)
            for (final r in frozen) portion(r, previous),
        ],
        photos: files,
      );
      if (change != null && localId != null) {
        changedCoffees.add(PlannedChange(localId, coffee, beanstats: change));
        continue;
      }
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
      final curveName = _curves[r];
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

  PlannedPortion portion(_Row r, BeanstatsSnapshot? previous) {
    final externalId = r['uuid'] as String;
    final localId = previous?.portionIds[externalId];
    final existing = previous?.labels[localId];
    final base = bqText(r['tag']) ?? 'BS';
    var label = base.substring(0, math.min(12, base.length));
    var index = 2;
    while (existing == null && !labels.add(label)) {
      final suffix = '-${index++}';
      label =
          base.substring(0, math.min(12 - suffix.length, base.length)) + suffix;
    }
    final date = bqLocalDate(r['freezeDate']);
    if (date == null) throw const FormatException('Missing freeze date');
    return PlannedPortion(
      externalId: externalId,
      localId: existing == null ? null : localId,
      label: existing ?? label,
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

/// Scale recordings carry a timestamp for each sample, in seconds.
ShotCurve? _sampledCurve(Object? data) {
  if (data is! List || data.isEmpty) return null;
  final times = <int>[];
  final weight = <double>[];
  final flow = <double>[];
  for (final sample in data) {
    if (sample case {
      'elapsedSeconds': final num t,
      'weightGrams': final num w,
    }) {
      times.add((t * 1000).round());
      weight.add(w.toDouble());
      if (sample['flowRateGramsPerSecond'] case final num f) {
        flow.add(f.toDouble());
      }
    } else {
      return null;
    }
  }
  return ShotCurve(
    timesMs: times,
    weight: weight,
    flow: flow.length == times.length ? flow : const [],
  );
}

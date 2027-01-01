import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/brew_ratio.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/l10n/app_localizations_en.dart';
import 'package:holybeans/ui/brews/brew_detail_fields.dart';
import 'package:holybeans/ui/brews/brew_draft.dart';
import 'package:holybeans/ui/brews/brew_share_text.dart';

import 'helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('dilution needs both weights but can omit TDS', () {
    for (final grams in [null, 0.0, -1.0, double.nan, double.infinity]) {
      expect(
        afterBypass(beverageGrams: 205.2, bypassGrams: grams, tdsPercent: 1.67),
        isNull,
      );
      expect(
        afterBypass(beverageGrams: grams, bypassGrams: 40, tdsPercent: 1.67),
        isNull,
      );
    }
    expect(
      afterBypass(beverageGrams: 205.2, bypassGrams: 40, tdsPercent: null),
      (grams: 245.2, tdsPercent: null),
    );
  });

  late AppDatabase db;
  late JournalRepository repo;
  late Brew brew;
  final s = AppLocalizationsEn();
  setUp(() async {
    db = memoryDatabase();
    addTearDown(db.close);
    repo = JournalRepository(db);
    final coffee = await repo.createCoffee(name: 'Test', roaster: 'Test');
    final id = await repo.createBrew(
      coffeeId: coffee,
      methodName: 'Origami S',
      doseGrams: 16.6,
      waterGrams: 250.7,
      beverageGrams: 205.2,
      bypassGrams: 40,
      tdsPercent: 1.67,
    );
    brew = (await repo.brew(id))!;
  });

  test(
    'displayed values preserve the original extraction and the hidden count',
    () {
      BrewDetailFields details(
        Set<BrewParameter> hidden, {
        bool reveal = false,
      }) => BrewDetailFields(
        strings: s,
        brew: brew,
        method: null,
        pours: BrewPours(),
        tools: const [],
        photoFiles: const [],
        hidden: hidden,
        reveal: reveal,
        cost: null,
      );
      final visible = details({});
      final stats = {for (final stat in visible.stats) stat.label: stat.value};
      expect(stats[s.bypassWater], '40 g');
      expect(stats[s.inCup], '245.2 g');
      expect(stats[s.finalTds], '≈ 1.40 %');
      expect(visible.tds, 1.67);
      expect(visible.ey, closeTo(20.643614, 0.000001));
      final hidden = details({BrewParameter.bypass});
      expect(hidden.hiddenCount, 1);
      expect(
        hidden.stats.map((stat) => stat.label),
        isNot(
          anyOf(
            contains(s.bypassWater),
            contains(s.inCup),
            contains(s.finalTds),
          ),
        ),
      );
      expect(
        details({BrewParameter.bypass}, reveal: true).stats.length,
        visible.stats.length,
      );
    },
  );

  test('sharing bypass never enables unselected measurements', () async {
    final coffee = (await db.select(db.coffees).get()).single;
    String share(Set<BrewParameter> fields) => BrewShareText.build(
      strings: s,
      brew: brew,
      coffee: coffee,
      components: const [],
      fields: fields,
    );
    expect(share({BrewParameter.bypass}), 'Bypass water: 40 g');
    expect(share({BrewParameter.tds}), 'TDS: 1.67 %');
    final text = share({
      BrewParameter.bypass,
      BrewParameter.tds,
      BrewParameter.beverage,
      BrewParameter.ey,
    });
    expect(text, contains('In cup: 245.2 g'));
    expect(text, contains('Final TDS: ≈ 1.4 %'));
    expect(text, contains('EY: 20.6 %'));
  });

  test('edits keep bypass, repeating requires an independent opt-in', () async {
    final settings = BrewParameterSettings(db);
    final edit = BrewDraft(existing: brew);
    final defaultCopy = BrewDraft(seed: brew, repeat: true);
    addTearDown(edit.dispose);
    addTearDown(defaultCopy.dispose);
    expect(edit.bypass.text, '40');
    expect(defaultCopy.bypass.text, isEmpty);
    await settings.saveHidden({BrewParameter.bypass});
    await settings.saveRepeated({BrewParameter.bypass});
    await settings.saveShared({BrewParameter.tds});
    final copy = BrewDraft(
      seed: brew,
      repeat: true,
      repeatFields: await settings.loadRepeated(),
    );
    addTearDown(copy.dispose);
    expect(copy.bypass.text, '40');
    expect(copy.tds.text, isEmpty);
    expect(await settings.loadHidden(), {BrewParameter.bypass});
    expect(await settings.loadShared(), {BrewParameter.tds});
  });

  test(
    'backup restores grams, rejects invalid data, and accepts older brews',
    () async {
      final backup = JournalBackup(db);
      final source = await backup.exportJson();
      await backup.restoreJson(source);
      final saved = (await repo.brew(brew.id))!;
      expect(saved.bypassGrams, 40);
      expect(saved.beverageGrams, 205.2);
      expect(saved.tdsPercent, 1.67);
      final data = jsonDecode(source) as Map<String, dynamic>;
      final row = data['data']['brews'][0] as Map<String, dynamic>;
      row['bypassGrams'] = -2;
      await expectLater(
        backup.restoreJson(jsonEncode(data)),
        throwsFormatException,
      );
      expect((await repo.brew(brew.id))!.bypassGrams, 40);
      data['version'] = 45;
      row.remove('bypassGrams');
      await backup.restoreJson(jsonEncode(data));
      expect((await repo.brew(brew.id))!.bypassGrams, isNull);
    },
  );
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/water_stock_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_sensory.dart';
import 'package:holybeans/domain/water_stock.dart';
import 'package:holybeans/ui/equipment/water_chart.dart';
import 'package:holybeans/ui/equipment/water_comparison.dart';
import 'package:holybeans/ui/equipment/water_doses.dart';
import 'package:holybeans/ui/equipment/water_profiles_page.dart';
import 'package:holybeans/ui/equipment/water_stocks.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

class _Bottles implements WaterStockSettings {
  Map<StockKey, WaterStock> saved = {};
  @override
  Future<Map<StockKey, WaterStock>> load() async => {...saved};

  @override
  Future<void> save(Iterable<WaterStock> stocks) async {
    saved = {for (final stock in stocks) stock.key: stock};
  }
}

void main() {
  final epsom = stockKey(WaterSalt.epsom, CalciumForm.dihydrate);
  final recipe = WaterRecipe(
    litres: 1,
    calcium: CalciumForm.dihydrate,
    mode: WaterCalculationMode.quantities,
    base: WaterComposition.distilled(),
    grams: {WaterSalt.epsom: .195, WaterSalt.sodiumBicarbonate: .005},
  );
  test('stock records retain final mass, volume and calcium hydration independently', () async {
    final folder = await Directory.systemTemp.createTemp('stocks-test');
    addTearDown(() => folder.delete(recursive: true));
    final file = File('${folder.path}/stocks.json');
    final settings = WaterStockSettings(file);
    expect(await settings.load(), isEmpty);
    final keys = [
      for (final form in CalciumForm.values)
        stockKey(WaterSalt.calciumChloride, form),
    ];
    await settings.save([
      WaterStock(
        key: keys.first,
        saltGrams: 1,
        total: 100,
        unit: StockUnit.grams,
      ),
      WaterStock(
        key: keys.last,
        saltGrams: 2,
        total: 100,
        unit: StockUnit.millilitres,
      ),
    ]);
    final stored = await WaterStockSettings(file).load();
    expect(stored.length, 2);
    expect(stored[keys.first]!.dose(.03), closeTo(3, .00001));
    expect(stored[keys.last]!.dose(.03), closeTo(1.5, .00001));
    expect(stored[keys.last]!.unit, StockUnit.millilitres);
    expect(stockKey(WaterSalt.epsom, CalciumForm.anhydrous), epsom);
    await file.writeAsString('[{"grams":1}]');
    await expectLater(settings.load(), throwsFormatException);
  });

  test('reject invalid stock inputs and excessive gypsum concentrations', () {
    for (final n in [0.0, -1.0, double.infinity, double.nan, 100.0]) {
      expect(
        () => WaterStock(
          key: epsom,
          saltGrams: n,
          total: 100,
          unit: StockUnit.grams,
        ),
        throwsFormatException,
      );
    }
    expect(
      () => WaterStock(
        key: stockKey(WaterSalt.gypsum, CalciumForm.dihydrate),
        saltGrams: 1,
        total: 100,
        unit: StockUnit.millilitres,
      ),
      throwsFormatException,
    );
  });

  test(
    'estimates require usable data, separate GH and KH and stay bounded',
    () {
      WaterSensory? estimate(double gh, double kh) => WaterSensory.estimate(
        WaterComposition(measuredGh: gh, measuredKh: kh),
      );
      expect(estimate(0, 0), isNull);
      expect(WaterSensory.estimate(WaterComposition(measuredGh: 50)), isNull);
      expect(
        WaterSensory.estimate(
          WaterComposition(
            measuredGh: 22,
            measuredKh: 12,
            ions: {WaterIon.calcium: .024, WaterIon.magnesium: .014},
          ),
        ),
        isNull,
      );
      expect(estimate(80, 40)!.body, 3);
      expect(estimate(80, 40)!.acidity, 3);
      expect(estimate(80, 0)!.acidity, 5);
      expect(estimate(80, 0)!.body, 3);
      expect(estimate(1e4, 1e4)!.clarity, 1);
      expect(estimate(1e4, 1e4)!.body, 5);
    },
  );

  Finder key(String name) => find.byKey(ValueKey(name));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  testWidgets(
    'save a stock by volume, weigh missing salt dry, scale and reset checklist',
    (t) async {
      final settings = _Bottles();
      final json = recipe.toJson();
      Widget view(double litres) => localizedApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WaterDoses(
              recipe: recipe,
              litres: litres,
              settings: settings,
              checklist: true,
            ),
          ),
        ),
      );
      await t.pumpWidget(view(1));
      await tap(t, key('water-use-stocks'));
      await tap(t, key('stock-edit-epsom'));
      await tap(t, key('stock-unit-millilitres'));
      await t.enterText(key('stock-salt'), '1');
      await tap(t, key('stock-save'));
      expect(settings.saved[epsom]!.unit, StockUnit.millilitres);
      expect(find.textContaining('19.5 mL'), findsOneWidget);
      expect(find.textContaining('Weigh dry'), findsOneWidget);
      final weigh = key('water-weigh-epsom');
      await tap(t, weigh);
      expect(t.widget<CheckboxListTile>(weigh).value, isTrue);
      await t.pumpWidget(view(2));
      await t.pumpAndSettle();
      expect(find.textContaining('39 mL'), findsOneWidget);
      expect(t.widget<CheckboxListTile>(weigh).value, isFalse);
      await tap(t, key('water-use-dry'));
      expect(find.textContaining('0.390 g'), findsOneWidget);
      expect(recipe.toJson(), json);
      await t.pumpWidget(
        localizedApp(home: WaterStocksPage(settings: settings)),
      );
      await t.pumpAndSettle();
      await tap(t, key('stock-epsom-dihydrate'));
      await tap(t, find.text('Delete'));
      await tap(t, find.text('Delete').last);
      expect(settings.saved, isEmpty);
    },
  );

  testWidgets('a stock too dilute for the recipe disables weighing', (t) async {
    final settings = _Bottles();
    await settings.save([
      WaterStock(
        key: epsom,
        saltGrams: .001,
        total: 100,
        unit: StockUnit.millilitres,
      ),
    ]);
    await t.pumpWidget(
      localizedApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WaterDoses(
              recipe: recipe,
              litres: 1,
              settings: settings,
              checklist: true,
            ),
          ),
        ),
      ),
    );
    await tap(t, key('water-use-stocks'));
    expect(find.textContaining('exceed the final volume'), findsOneWidget);
    expect(
      t.widget<CheckboxListTile>(key('water-weigh-epsom')).onChanged,
      isNull,
    );
  });

  testWidgets(
    'compare and swap saved waters, inspect guidance and select a reference',
    (t) async {
      t.view.physicalSize = const Size(320, 1100);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      const a = WaterProfile(
        id: 'a',
        name: 'First',
        ghPpmAsCaCO3: 30,
        khPpmAsCaCO3: 15,
      );
      const b = WaterProfile(
        id: 'b',
        name: 'Second',
        ghPpmAsCaCO3: 80,
        khPpmAsCaCO3: 40,
      );
      await t.pumpWidget(
        localizedApp(home: const WaterComparisonPage(profiles: [a, b])),
      );
      await t.pumpAndSettle();
      expect(find.text('+50'), findsOneWidget);
      expect(find.text('Clarity'), findsOneWidget);
      await tap(t, key('water-swap'));
      expect(find.text('-50'), findsOneWidget);
      await tap(t, find.byTooltip('How to read the bars'));
      expect(find.textContaining('Five illustrative levels'), findsOneWidget);
      await t.tap(find.text('Close'));
      await t.pumpAndSettle();
      await t.drag(find.byType(ListView).first, const Offset(0, 600));
      await t.pumpAndSettle();
      await tap(t, key('water-compare-B'));
      await tap(t, find.text('References'));
      await t.enterText(key('water-search'), 'rao');
      await t.pumpAndSettle();
      await tap(t, find.textContaining('Rao/Perger').first);
      expect(
        find.descendant(
          of: key('water-compare-B'),
          matching: find.textContaining('Rao/Perger'),
        ),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'select one reference on the chart without loading the entire catalog',
    (t) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      await repo.createWaterProfile(
        name: 'Daily',
        ghPpmAsCaCO3: 50,
        khPpmAsCaCO3: 20,
      );
      await t.pumpWidget(
        localizedApp(
          home: Scaffold(
            body: WaterProfilesList(repository: repo, showArchived: false),
          ),
        ),
      );
      await t.pumpAndSettle();
      await tap(t, key('toggle-water-graph'));
      await tap(t, key('water-pick-reference'));
      await tap(t, find.textContaining('Barista Hustle').first);
      final points = t.widget<WaterChart>(find.byType(WaterChart)).points;
      expect(points, hasLength(2));
      expect(points.last.kind, WaterPointKind.reference);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump(const Duration(milliseconds: 10));
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/ui/equipment/water_calculator_model.dart';
import 'package:holybeans/ui/equipment/water_calculator_result.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:holybeans/ui/equipment/water_profiles_page.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const sey = WaterProfile(
    id: 'sey',
    name: 'SEY',
    ghPpmAsCaCO3: 22,
    khPpmAsCaCO3: 12,
    calciumPpm: .024,
    magnesiumPpm: .014,
  );
  test('resolve a conflicting GH without changing the saved analysis', () {
    final model = WaterCalculatorModel(targetWater: sey);
    addTearDown(model.dispose);
    expect(model.hasConflict, isTrue);
    model.resolveTargetGh(useIons: false);
    expect(model.hasConflict, isFalse);
    expect(model.recipe!.result.gh, closeTo(22, .001));
    expect(model.recipe!.target![WaterIon.calcium], isNull);
    model.useTarget(sey);
    model.resolveTargetGh(useIons: true);
    expect(model.recipe!.result.gh, closeTo(.118, .001));
    expect(model.savedTarget!.measuredGh, isNull);
    model.useWater(sey);
    expect(model.hasConflict, isTrue);
    model.resolveBaseGh(useIons: true);
    expect(model.initialComposition!.gh, closeTo(.118, .001));
    expect(compositionOf(sey).gh, 22);
    expect(
      WaterComposition(
        measuredGh: 22,
        ions: WaterPreset.seyShop.composition.ions,
      ).conflictingGh,
      isFalse,
    );
  });

  test('adapting a recipe keeps the selected inventory', () {
    final model = WaterCalculatorModel();
    addTearDown(model.dispose);
    final original = model.availableSalts.toSet();
    model.choosePreset(WaterPreset.raoPerger, includeSalts: false);
    expect(model.availableSalts, original);
    expect(model.missingPresetSalts, {
      WaterSalt.magnesiumChloride,
      WaterSalt.potassiumBicarbonate,
    });
    expect(model.recipe!.grams[WaterSalt.magnesiumChloride], 0);
    model.usePresetSalts();
    expect(model.recipe!.grams[WaterSalt.magnesiumChloride], greaterThan(0));
  });

  test('fresh manual mix starts empty and keeps weighed grams until scaling is enabled', () {
    final model = WaterCalculatorModel(
      initialMode: WaterCalculationMode.quantities,
    );
    addTearDown(model.dispose);
    expect(model.recipe!.grams.values, everyElement(0));
    model.amounts[WaterSalt.epsom]!.text = '0.195';
    model.litres.text = '2';
    expect(model.recipe!.grams[WaterSalt.epsom], .195);
    model.scaleDoses = true;
    model.litres.text = '4';
    expect(model.recipe!.grams[WaterSalt.epsom], .39);
    expect(formatWaterDose(.000024), endsWith(' mg'));
    expect(formatWaterDose(.0000001), startsWith('< '));
  });

  testWidgets(
    'short screens keep the calculator beside the list and offer all three tasks',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      await repo.createWaterProfile(
        name: 'Daily',
        ghPpmAsCaCO3: 80,
        khPpmAsCaCO3: 40,
      );
      tester.view.physicalSize = const Size(850, 380);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          home: Scaffold(
            body: SizedBox(
              height: 150,
              child: WaterProfilesList(repository: repo, showArchived: false),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final entry = find.byKey(const ValueKey('open-water-calculator'));
      expect(
        tester.getRect(entry).right,
        lessThan(tester.getRect(find.text('Daily')).left),
      );
      expect(find.text('80').hitTestable(), findsOneWidget);
      await tester.tap(entry);
      await tester.pumpAndSettle();
      for (final mode in WaterCalculationMode.values) {
        expect(find.byKey(ValueKey('water-task-${mode.name}')), findsOneWidget);
      }
      await tester.tap(find.byKey(const ValueKey('water-task-quantities')));
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('water-amount-epsom'));
      await tester.ensureVisible(input);
      await tester.enterText(input, '0.195');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      final litres = find.byKey(const ValueKey('water-litres'));
      await tester.ensureVisible(litres);
      await tester.enterText(litres, '2');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<WaterCalculatorResult>(find.byType(WaterCalculatorResult))
            .recipe
            .grams[WaterSalt.epsom],
        .195,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'review, cancel, link, prepare and scale a reconstructed profile',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final id = await repo.createWaterProfile(
        name: sey.name,
        ghPpmAsCaCO3: 22,
        khPpmAsCaCO3: 12,
        minerals: const WaterMinerals(calcium: .024, magnesium: .014),
        notes: 'Notes',
        tdsPpm: 42,
        ph: 7,
      );
      final original = await db.select(db.waterProfiles).getSingle();
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: WaterProfilesList(repository: repo, showArchived: false),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.pumpAndSettle();
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      Finder key(String id) => find.byKey(ValueKey(id));
      await tap(key('water-prepare-$id'));
      expect(find.byType(WaterCalculatorResult), findsNothing);
      expect(key('water-save-result'), findsNothing);
      await tap(find.text('Use GH and KH only'));
      await tap(key('water-view-result'));
      expect(key('water-save-result'), findsOneWidget);
      await tap(key('water-link-recipe'));
      await tap(find.text('Cancel').last);
      expect(await db.select(db.waterProfiles).getSingle(), original);
      await tap(key('water-link-recipe'));
      await tap(find.text('Link recipe').last);
      final linked = await db.select(db.waterProfiles).getSingle();
      expect(linked.id, id);
      expect(linked.tdsPpm, 42);
      expect(linked.ph, 7);
      expect(linked.notes, 'Notes');
      final recipe = WaterRecipe.fromJson(linked.recipeJson!);
      expect(recipe.result.gh, closeTo(22, .001));
      await expectLater(
        repo.equipment.linkWaterRecipe(original, recipe),
        throwsStateError,
      );
      await tap(key('water-prepare-$id'));
      final salt = recipe.grams.entries.firstWhere((e) => e.value > 0);
      final check = key('water-weigh-${salt.key.name}');
      await tap(check);
      expect(tester.widget<CheckboxListTile>(check).value, isTrue);
      await tap(find.text('2 L'));
      expect(tester.widget<CheckboxListTile>(check).value, isFalse);
      expect(
        find.textContaining(formatWaterDose(salt.value * 2)),
        findsWidgets,
      );
      expect(await db.select(db.waterProfiles).getSingle(), linked);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
}

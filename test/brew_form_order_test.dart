import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/photo_store.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/ui/brews/brew_form.dart';
import 'package:holybeans/ui/brews/brew_form_sections.dart';
import 'package:holybeans/ui/brews/extraction_timer.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/optional_rating_slider.dart';
import 'package:holybeans/ui/core/photo_widgets.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _field(String label) => find.widgetWithText(TextFormField, label);

void _expectOrder(WidgetTester tester, List<Finder> fields) {
  var last = double.negativeInfinity;
  for (final field in fields) {
    expect(field, findsOneWidget);
    final y = tester.getTopLeft(field).dy;
    expect(y, greaterThan(last), reason: 'Position of $field');
    last = y;
  }
}

void main() {
  for (final espresso in [false, true]) {
    final methodName = espresso ? 'Linea Micra' : 'V60';
    testWidgets('$methodName keeps the brewing sequence and saved fields', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final services = AppServices(
        database: db,
        repository: repo,
        photos: PhotoStore(Directory.systemTemp),
      );
      final coffee = await repo.createCoffee(
        name: 'Santa Rosa',
        roaster: 'Test',
        initialGrams: 250,
      );
      final method = await repo.createMethod(
        name: methodName,
        category: espresso ? 'espresso' : 'pourover',
      );
      final tool = await repo.createMethodTool(
        methodId: method,
        name: 'Funnel',
      );
      final grinder = await repo.createGrinder(
        name: 'Mill',
        hasAdjustableRpm: true,
        hasAdjustableFeederRpm: true,
      );
      final water = await repo.createWaterProfile(name: 'Spring');
      final coffees = await repo.allCoffees();
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showFormSheet<BrewFormResult>(
                  context,
                  BrewForm(
                    services: services,
                    coffees: coffees,
                    initialCoffeeId: coffee,
                    initialMethodId: method,
                    initialDoseGrams: 18,
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final model = tester
          .widget<BrewEquipmentSection>(find.byType(BrewEquipmentSection))
          .model;
      model.selectGrinder(grinder);
      model.selectWaterProfile(water);
      final draft = model.draft;
      draft.grindRpm.text = '900';
      draft.feederRpm.text = '60';
      draft.temperature.text = '93';
      if (espresso) {
        draft.profile.text = 'Classic';
        draft.pressure.text = '9';
        draft.preinfusion.text = '5';
        draft.firstDrip.text = '7';
      } else {
        draft.water.text = '270';
        draft.pours
          ..setCount(BrewPourKind.bloom, 1)
          ..setCount(BrewPourKind.pour, 3);
        draft.bloom.text = '45';
      }
      draft.beverage.text = espresso ? '36' : '220';
      draft.tds.text = espresso ? '10' : '1.4';
      draft.notes.text = 'Cocoa';
      await tester.pumpAndSettle();
      final chip = find.widgetWithText(FilterChip, 'Funnel');
      _expectOrder(tester, [
        _key('method:$method'),
        find.text('Equipment'),
        _key('grinder:$grinder'),
        _field('Grind setting'),
        _key('brew-grind-rpm'),
        _key('brew-feeder-rpm'),
        _key('water-profile:$water'),
        if (espresso) _key('brew-profile'),
        chip,
        find.text('Recipe'),
        _field('Dose (g)'),
        _key('brew-ratio-control'),
        _field('Temperature (°C)'),
        if (espresso) ...[
          _key('brew-pressure'),
          _key('pressure-assistant'),
        ] else ...[
          find.text('Blooms and pours'),
          _key('brew-bloom-count-1'),
          _key('brew-pour-details'),
          _key('brew-water-plan'),
          _key('pour-assistant'),
        ],
        find.text('Extraction'),
        find.byType(ExtractionTimerField),
        if (espresso) _key('brew-first-drip'),
        find.text('Result'),
        _field('Beverage weight (g)'),
        _field('TDS (%)'),
        find.text('Tasting'),
        find.byType(OptionalRatingSlider),
        _field('Notes'),
        find.byType(PhotosField),
        _key('brew-consumption'),
      ]);
      expect(find.byType(ExpansionTile), findsNWidgets(espresso ? 0 : 2));
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.widget<FilterChip>(chip).selected, isTrue);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(BrewForm), findsNothing);
      final saved = await db.select(db.brews).getSingle();
      expect((await db.select(db.brewToolSelections).getSingle()).toolId, tool);
      expect(saved.grinderId, grinder);
      expect((saved.grindRpm, saved.feederRpm), (900, 60));
      expect(saved.waterProfileId, water);
      expect(saved.temperatureC, 93);
      expect(saved.beverageGrams, espresso ? 36 : 220);
      expect(saved.tdsPercent, espresso ? 10 : 1.4);
      expect(saved.notes, 'Cocoa');
      if (espresso) {
        expect(saved.profileName, 'Classic');
        expect(saved.pressureBar, 9);
        expect(saved.preinfusionSeconds, 5);
        expect(saved.firstDripSeconds, 7);
      } else {
        expect(saved.waterGrams, 270);
        expect((saved.bloomCount, saved.pourCount), (1, 3));
        expect(saved.bloomSeconds, 45);
      }

      await services.parameterSettings.saveHidden({
        for (final field in BrewParameter.values)
          if (field.canHide) field,
      });
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      for (final title in [
        'Equipment',
        'Blooms and pours',
        'Result',
        'Tasting',
      ]) {
        expect(find.text(title), findsNothing);
      }
      _expectOrder(tester, [
        find.text('Recipe'),
        _field('Dose (g)'),
        find.text('Extraction'),
        find.byType(ExtractionTimerField),
        _key('brew-consumption'),
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }
}

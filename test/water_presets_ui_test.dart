import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/equipment/water_calculator_inputs.dart';
import 'package:holybeans/ui/equipment/water_calculator_model.dart';
import 'package:holybeans/ui/equipment/water_calculator_result.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';

import 'helpers/ui_test_support.dart';

void main() {
  for (final locale in ['es', 'en']) {
    testWidgets('select and scale salt recipes with large text ($locale)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final model = WaterCalculatorModel();
      addTearDown(model.dispose);
      late AppLocalizations s;
      await tester.pumpWidget(
        localizedApp(
          locale: Locale(locale),
          home: Scaffold(
            body: Builder(
              builder: (context) {
                s = AppLocalizations.of(context);
                return AnimatedBuilder(
                  animation: model,
                  builder: (context, _) => ListView(
                    children: [
                      WaterCalculatorInputs(
                        model: model,
                        savedProfiles: const [],
                      ),
                      WaterCalculatorResult(recipe: model.recipe!),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final scroll = find.byType(Scrollable).first;
      expect(find.text('GH 80 · KH 40'), findsWidgets);
      for (final preset in [
        WaterPreset.hendon,
        WaterPreset.holyWater,
        WaterPreset.raoLotus,
        WaterPreset.gwoNoSeaSalt,
        WaterPreset.budapestBh,
      ]) {
        final hardness = waterSummary(preset.composition);
        final selector = find.byKey(const ValueKey('water-preset'));
        await tester.drag(scroll, const Offset(0, 3000));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(selector, 200, scrollable: scroll);
        await tester.pumpAndSettle();
        await tester.tap(selector);
        await tester.pumpAndSettle();
        final option = find.text(presetLabel(s, preset));
        await tester.enterText(
          find.byKey(const ValueKey('water-search')),
          presetLabel(s, preset).toLowerCase(),
        );
        tester.testTextInput.hide();
        await tester.pumpAndSettle();
        final row = find
            .ancestor(of: option, matching: find.byType(ListTile))
            .first;
        expect(
          find.descendant(of: row, matching: find.text(hardness)),
          findsOneWidget,
        );
        final missing = model.missingFor(preset);
        await tester.tap(option);
        await tester.pumpAndSettle();
        if (missing.isNotEmpty) {
          await tester.tap(find.text(s.waterUseRecipeSalts).last);
          await tester.pumpAndSettle();
        }
        expect(
          find.descendant(of: selector, matching: find.text(hardness)),
          findsOneWidget,
        );
        expect(model.missingPresetSalts, isEmpty);
        if (preset == WaterPreset.holyWater) {
          final remove = find.byKey(
            const ValueKey('water-remove-potassiumBicarbonate'),
          );
          await tester.ensureVisible(remove);
          await tester.pumpAndSettle();
          await tester.tap(remove);
          await tester.pumpAndSettle();
          expect(remove, findsNothing);
          expect(model.missingPresetSalts, isNotEmpty);
        }
        expect(model.preset, preset);
        expect(tester.takeException(), isNull);
      }
      model.choosePreset(WaterPreset.holyWater);
      model.litres.text = '5';
      await tester.pumpAndSettle();
      final dose = find.byKey(
        const ValueKey('water-dose-potassiumBicarbonate'),
      );
      await tester.scrollUntilVisible(dose, 180, scrollable: scroll);
      expect(tester.widget<Text>(dose).data, '0.230 g');
      expect(
        find.byKey(const ValueKey('water-dose-sodiumBicarbonate')),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

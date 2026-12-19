import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/ui/brews/brew_dose_resolver.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'helpers/test_database.dart';

Future<void> ready(BrewFormModel model) async {
  for (var i = 0; i < 500 && model.busy; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  expect(model.busy, isFalse);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final fresh in [0.0, 5.0, 25.0]) {
    test(
      'direct Brew with $fresh fresh grams preserves stock and origin',
      () async {
        final db = memoryDatabase();
        final repo = JournalRepository(db);
        final coffee = await repo.createCoffee(
          name: 'Frozen',
          roaster: 'R',
          initialGrams: 900 + fresh,
        );
        final lot = (await repo.coffeeLots(coffee)).single.id;
        await repo.freezeCoffee(
          lotId: lot,
          grams: 900,
          frozenDate: '2026-10-19',
        );
        final method = await repo.createMethod(
          name: 'V60',
          category: 'pourover',
        );
        final model = BrewFormModel(
          services: AppServices.forJournal(
            repo,
            parameterSettings: BrewParameterSettings(db),
          ),

          coffees: await repo.allCoffees(),
          initialCoffeeId: coffee,
          initialMethodId: method,
          initialDoseGrams: 18,
        );
        try {
          await ready(model);
          model.draft.dose.text = '18';
          var prompts = 0;
          final result = await model.save(
            chooseFrozen: (gap) async {
              prompts++;
              expect(gap.needed, 18 - fresh);
              return DoseCompletion(
                frozen: {gap.portions.single.id: gap.needed},
              );
            },
          );
          expect(result, isNotNull);
          expect(prompts, fresh < 18 ? 1 : 0);
          final brew = (await repo.allBrews()).single;
          expect(brew.frozenDoseGrams, fresh < 18 ? 18 - fresh : null);
          expect((await repo.coffeeLot(lot))!.overdrawGrams ?? 0, 0);
          expect(
            (await repo.frozenPortionsForLot(lot)).single.remainingGrams,
            fresh < 18 ? 900 - (18 - fresh) : 900,
          );
          await repo.deleteBrew(brew.id);
          expect(
            (await repo.frozenPortionsForLot(lot)).single.remainingGrams,
            900,
          );
          expect((await repo.coffeeLot(lot))!.remainingGrams, fresh);
        } finally {
          model.dispose();
          await db.close();
        }
      },
    );
  }
  for (final change in ['cancel', 'lot', 'dose']) {
    test(
      'a second save and $change during selection preserve both balances',
      () async {
        final db = memoryDatabase();
        final repo = JournalRepository(db);
        final coffee = await repo.createCoffeeWithComponents(
          name: 'Frozen',
          roaster: 'R',
          components: const [],
          initialGrams: 900,
          freeze: const FreezeRequest(grams: 900, frozenDate: '2026-10-19'),
        );
        final lot = (await repo.coffeeLots(coffee)).single.id;
        final method = await repo.createMethod(
          name: 'V60',
          category: 'pourover',
        );
        final model = BrewFormModel(
          services: AppServices.forJournal(
            repo,
            parameterSettings: BrewParameterSettings(db),
          ),

          coffees: await repo.allCoffees(),
          initialCoffeeId: coffee,
          initialMethodId: method,
          initialDoseGrams: 18,
        );
        try {
          await ready(model);
          final entered = Completer<void>();
          final response = Completer<DoseCompletion?>();
          final saving = model.save(
            chooseFrozen: (_) {
              entered.complete();
              return response.future;
            },
          );
          await entered.future;
          expect(await model.save(), isNull);
          if (change == 'lot') model.lotId = null;
          if (change == 'dose') model.draft.dose.text = '20';
          response.complete(
            change == 'cancel'
                ? null
                : DoseCompletion(
                    frozen: {
                      (await repo.frozenPortionsForLot(lot)).single.id: 18,
                    },
                  ),
          );
          expect(await saving, isNull);
          expect(await repo.allBrews(), isEmpty);
          expect(
            (await repo.frozenPortionsForLot(lot)).single.remainingGrams,
            900,
          );
          expect((await repo.coffeeLot(lot))!.remainingGrams, 0);
        } finally {
          model.dispose();
          await db.close();
        }
      },
    );
  }
}

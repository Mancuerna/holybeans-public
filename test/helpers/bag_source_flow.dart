import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/frozen_brew.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/beans/freezer_widgets.dart';
import 'package:holybeans/ui/brews/brew_form.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'ui_test_support.dart';

Future<void> exerciseBagSources(WidgetTester tester, AppDatabase db) async {
  final repo = JournalRepository(db);
  final coffee = await repo.createCoffee(
    name: 'Two roasts',
    roaster: 'R',
    initialGrams: 100,
  );
  final a = (await repo.coffeeLots(coffee)).single.id;
  final b = await repo.coffees.saveBag(
    coffee,
    requestId: 'second-roast',
    roastDate: null,
    purchaseDate: null,
    grams: 250,
    priceCents: 1600,
  );
  final method = await repo.createMethod(name: 'V60', category: 'pourover');
  final portionA = await repo.freezeCoffee(
    lotId: a,
    grams: 18,
    frozenDate: '2026-01-01',
  );
  final brew = await repo.createBrew(
    coffeeId: coffee,
    lotId: a,
    methodId: method,
    methodName: 'V60',
    doseGrams: 18,
    frozenSource: FrozenBrewSource(portionId: portionA, lotId: a, grams: 18),
  );
  final lots = await repo.coffeeLots(coffee);
  final coffees = await repo.allCoffees();
  final saved = await repo.brew(brew);
  await tester.pumpWidget(
    localizedApp(
      locale: const Locale('en'),
      home: Scaffold(
        body: Builder(
          builder: (context) => Column(
            children: [
              TextButton(
                onPressed: () =>
                    showFreezeSheet(context, repo.freezer, lots: lots),
                child: const Text('Freeze bag'),
              ),
              TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => BrewForm(
                    services: AppServices.forJournal(
                      repo,
                      parameterSettings: BrewParameterSettings(db),
                    ),
                    coffees: coffees,
                    existing: saved,
                    editDoseSource: true,
                    initialMethodId: method,
                  ),
                ),
                child: const Text('Correct brew'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  Future<void> tap(Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  await tap(find.text('Freeze bag'));
  await tap(find.byKey(const ValueKey('freeze-bag')));
  await tap(find.textContaining(bagCode(b)).last);
  final grams = find.byKey(const ValueKey('freeze-grams'));
  await tester.ensureVisible(grams);
  await tester.enterText(grams, '25');
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
  await tap(find.byKey(const ValueKey('freeze-save')));
  final portionB = (await repo.frozenPortionsForLot(b)).single;
  expect(portionB.remainingGrams, 25);
  await tap(find.text('Correct brew'));
  await tap(find.byKey(ValueKey('$coffee-$a')));
  await tap(find.textContaining(bagCode(b)).last);
  await tap(find.byKey(ValueKey('dose-source-$b')));
  await tap(find.textContaining(portionB.label).last);
  await tap(find.widgetWithText(FilledButton, 'Save').last);
  expect((await repo.brew(brew))!.lotId, b);
  expect((await repo.frozenPortionsForLot(a)).single.remainingGrams, 18);
  expect((await repo.frozenPortionsForLot(b)).single.remainingGrams, 7);
  expect((await repo.coffeeLot(a))!.remainingGrams, 82);
  expect((await repo.coffeeLot(b))!.remainingGrams, 225);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
}

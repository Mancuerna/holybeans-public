import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_mutations.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_form.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/brews/brew_recipe_header.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late String coffee;
  late String lot;
  late String espresso;
  late String filter;
  final s = lookupAppLocalizations(const Locale('es'));
  final date = DateTime(2025, 3, 30, 12);

  setUp(() async {
    db = memoryDatabase();
    repo = JournalRepository(db);
    coffee = await repo.createCoffee(
      name: 'Test',
      roaster: '',
      initialGrams: 250,
    );
    lot = (await repo.coffeeLots(coffee)).single.id;
    espresso = await repo.createMethod(name: 'Machine', category: 'espresso');
    filter = await repo.createMethod(name: 'V60', category: 'pourover');
  });
  tearDown(() => db.close());

  Future<String> log(DateTime at, {double? dose = 10}) => repo.createBrew(
    coffeeId: coffee,
    lotId: lot,
    methodId: filter,
    methodName: 'V60',
    doseGrams: dose,
    brewedAt: at,
  );

  Future<BrewFormModel> open(
    WidgetTester tester, {
    Brew? existing,
    Brew? repeat,
  }) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final coffees = await repo.allCoffees();
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('es'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<BrewFormResult>(
                isScrollControlled: true,
                context: context,
                builder: (_) => BrewForm(
                  services: AppServices.forJournal(
                    repo,
                    parameterSettings: BrewParameterSettings(db),
                  ),
                  coffees: coffees,
                  existing: existing,
                  repeat: repeat != null,
                  seed: repeat,
                  initialCoffeeId: coffee,
                  initialMethodId: repeat == null ? espresso : filter,
                  initialDoseGrams: 18,
                ),
              ),
              child: const Text('Go'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    return tester.widget<BrewRecipeHeader>(find.byType(BrewRecipeHeader)).model;
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  }

  testWidgets(
    'draft reacts to limit, espresso ratio, dose and share without blocking save',
    (tester) async {
      final mutations = JournalMutations(repo);
      final model = await open(tester);
      final adjust = find.text(s.caffeineAdjustShare);
      expect(adjust, findsNothing);
      await mutations.saveCaffeineGoal(144);
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineWouldReach), findsOneWidget);
      model.draft.beverage.text = '18';
      await tester.pumpAndSettle();
      expect(adjust, findsNothing);
      model.draft.beverage.text = '54';
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineWouldExceed), findsOneWidget);
      expect(find.textContaining('171 mg / 144 mg'), findsOneWidget);
      expect(find.textContaining('27 mg'), findsOneWidget);
      model.draft.dose.clear();
      await tester.pumpAndSettle();
      expect(adjust, findsNothing);
      model.draft.dose.text = '18';
      await tester.pumpAndSettle();
      await tester.tap(adjust);
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.caffeineHalf));
      await tester.tap(find.text(s.save).last);
      await tester.pumpAndSettle();
      expect(model.draft.consumedPercent, 50);
      expect(adjust, findsNothing);
      await mutations.saveCaffeineGoal(80);
      await tester.pumpAndSettle();
      expect(adjust, findsOneWidget);
      await tester.tap(find.text(s.save));
      await tester.pumpAndSettle();
      expect((await repo.brewsOfCoffee(coffee)).single.consumedPercent, 50);
      await close(tester);
    },
  );

  testWidgets('changing method and switching to decaf updates the preview', (
    tester,
  ) async {
    final decaf = await repo.insertCoffee(
      const CoffeeEntryInput(
        name: 'Decaf',
        roaster: '',
        initialGrams: 50,
        components: [],
        isDecaf: true,
      ),
    );
    await JournalMutations(repo).saveCaffeineGoal(160);
    final model = await open(tester);
    expect(find.text(s.caffeineAdjustShare), findsNothing);
    await model.selectMethod(filter);
    await tester.pumpAndSettle();
    expect(find.textContaining('162 mg / 160 mg'), findsOneWidget);
    model.selectCoffee(decaf.id);
    await tester.pumpAndSettle();
    expect(find.text(s.caffeineAdjustShare), findsNothing);
    await close(tester);
  });

  testWidgets(
    'edits replace the original, respect local dates and count archived brews',
    (tester) async {
      final original = await log(date);
      await log(DateTime(2025, 3, 29, 23, 59));
      await log(DateTime(2025, 3, 31));
      await JournalMutations(repo).saveCaffeineGoal(180);
      final model = await open(tester, existing: await repo.brew(original));
      expect(find.text(s.caffeineAdjustShare), findsNothing);
      final other = await log(DateTime(2025, 3, 30));
      await repo.setBrewArchived(other, archived: true);
      await log(date, dose: null);
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineWouldReach), findsOneWidget);
      expect(find.text(s.caffeinePartial), findsOneWidget);
      model.setBrewedAt(DateTime(2025, 4));
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineAdjustShare), findsNothing);
      model.setBrewedAt(date);
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineWouldReach), findsOneWidget);
      await JournalMutations(repo).saveCaffeineGoal(null);
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineAdjustShare), findsNothing);
      await close(tester);
    },
  );

  testWidgets(
    'repeat counts its seed and a zero share hides an existing warning',
    (tester) async {
      final original = await log(date);
      await JournalMutations(repo).saveCaffeineGoal(90);
      final model = await open(tester, repeat: await repo.brew(original));
      model.setBrewedAt(date);
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineAlreadyReached), findsOneWidget);
      expect(find.textContaining('180 mg / 90 mg'), findsOneWidget);
      await tester.tap(find.text(s.caffeineAdjustShare));
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.caffeineNone));
      await tester.tap(find.text(s.save).last);
      await tester.pumpAndSettle();
      expect(find.text(s.caffeineAdjustShare), findsNothing);
      expect(model.draft.consumedPercent, 0);
      await close(tester);
    },
  );
}

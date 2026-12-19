import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/ui/beans/freezer_widgets.dart';
import 'package:holybeans/ui/brews/brew_dose_resolver.dart';
import 'package:holybeans/ui/brews/brew_frozen_picker.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  testWidgets('Spanish portion error wraps and clears when the total changes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 1000));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final id = await repo.createCoffee(
      name: 'Bulk',
      roaster: 'R',
      initialGrams: 250,
    );
    final lots = await repo.coffeeLots(id);
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('es'),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showFreezeSheet(context, repo.freezer, lots: lots),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('freeze-split')));
    await tester.pumpAndSettle();
    final save = find.byKey(const ValueKey('freeze-save'));
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    const message =
        'Indica un peso que quepa en el total y genere entre 1 y 500 porciones.';
    final error = find.text(message);
    await tester.ensureVisible(error);
    final paragraph = tester.renderObject<RenderParagraph>(error);
    expect(paragraph.didExceedMaxLines, isFalse);
    final boxes = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: message.length),
    );
    expect(boxes.last.bottom, greaterThan(boxes.first.bottom));

    final total = find.byKey(const ValueKey('freeze-grams'));
    await tester.ensureVisible(total);
    await tester.enterText(total, '250');
    await tester.pumpAndSettle();
    expect(error, findsNothing);
    expect(find.text('Introduce un número válido'), findsNothing);
    expect(find.textContaining('Se crearán 2 porciones'), findsOneWidget);
  });

  for (final remainder in [true, false]) {
    testWidgets(
      'freeze division preview and saved inventory, remainder $remainder',
      (tester) async {
        final db = memoryDatabase();
        addTearDown(db.close);
        final repo = JournalRepository(db);
        final id = await repo.createCoffee(
          name: 'Bulk',
          roaster: 'R',
          initialGrams: 950,
        );
        final lots = await repo.coffeeLots(id);
        await tester.pumpWidget(
          localizedApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showFreezeSheet(context, repo.freezer, lots: lots),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const ValueKey('freeze-grams')),
          '950',
        );
        await tester.tap(find.byKey(const ValueKey('freeze-split')));
        await tester.pumpAndSettle();
        expect(find.text('Create 9 portions of 100 g.'), findsOneWidget);
        if (!remainder) {
          await tester.ensureVisible(
            find.byKey(const ValueKey('freeze-remainder')),
          );
          await tester.tap(find.byKey(const ValueKey('freeze-remainder')));
          await tester.pumpAndSettle();
        }
        final save = find.byKey(const ValueKey('freeze-save'));
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          save,
          200,
          scrollable: find
              .descendant(
                of: find.byType(BottomSheet),
                matching: find.byType(Scrollable),
              )
              .first,
        );
        await tester.pumpAndSettle();
        final action = tester.widget<FilledButton>(save).onPressed!;
        action();
        action();
        await tester.pumpAndSettle();
        expect(
          (await repo.frozenPortionsForLot(lots.single.id)).length,
          remainder ? 10 : 9,
        );
        expect(
          (await repo.coffeeLot(lots.single.id))!.remainingGrams,
          remainder ? 0 : 50,
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets(
    'frozen picker cancels without choosing and identifies the portion',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final coffee = await repo.createCoffee(
        name: 'Bean',
        roaster: 'R',
        initialGrams: 900,
      );
      final lot = (await repo.coffeeLots(coffee)).single.id;
      await repo.freezeCoffeePortions(
        lotId: lot,
        amounts: [100, 800],
        frozenDate: '2026-10-19',
      );
      final portions = await repo.frozenPortionsForLot(lot);
      DoseCompletion? chosen;
      await tester.pumpWidget(
        localizedApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await chooseFrozenForBrew(context, (
                    portions: portions,
                    base: 0.0,
                    fresh: 0.0,
                    needed: 18.0,
                  ));
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(chosen, isNull);
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('brew-frozen-${portions.last.id}')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('brew-complete-dose')));
      await tester.pumpAndSettle();
      expect(chosen!.frozen, {portions.last.id: 18});
      expect((await repo.frozenPortionsForLot(lot)).last.remainingGrams, 800);
    },
  );

  testWidgets(
    'Spanish picker combines partial amounts and offers a safe reduction',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final coffee = await repo.createCoffee(
        name: 'C',
        roaster: 'R',
        initialGrams: 20,
      );
      final lot = (await repo.coffeeLots(coffee)).single.id;
      final id = await repo.freezeCoffee(
        lotId: lot,
        grams: 10,
        frozenDate: '2026-10-19',
      );
      final portions = await repo.frozenPortionsForLot(lot);
      DoseCompletion? chosen;
      var enough = true;
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  chosen = await chooseFrozenForBrew(context, (
                    base: 10.0,
                    needed: 6.0,
                    fresh: enough ? 10.0 : 0.0,
                    portions: enough ? portions : [],
                  ));
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(find.text('Open'));
      expect(find.textContaining('Faltan 6 g'), findsOneWidget);
      final save = find.byKey(const ValueKey('brew-complete-dose'));
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tap(find.byKey(const ValueKey('brew-unfrozen')));
      final field = find.byKey(const ValueKey('brew-completion-grams-null'));
      await tester.enterText(field, '7');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.enterText(field, '2');
      await tester.pumpAndSettle();
      expect(find.textContaining('Faltan 4 g'), findsOneWidget);
      await tap(find.byKey(ValueKey('brew-frozen-$id')));
      await tap(save);
      expect(chosen!.fresh, 2);
      expect(chosen!.frozen, {id: 4});
      enough = false;
      await tap(find.text('Open'));
      expect(find.textContaining('No hay suficiente café'), findsOneWidget);
      expect(save, findsNothing);
      await tap(find.byKey(const ValueKey('brew-adjust-dose')));
      expect(chosen!.adjust, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}

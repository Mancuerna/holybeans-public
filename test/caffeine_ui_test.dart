import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/caffeine/percentage_tile.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  testWidgets('composition saves both percentages together', (tester) async {
    var values = (0, 0);
    await tester.pumpWidget(
      localizedApp(
        home: Scaffold(
          body: CoffeeCompositionTile(
            robusta: 0,
            decaf: 0,
            onChanged: (r, d) => values = (r, d),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('coffee-composition')));
    await tester.pumpAndSettle();
    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    sliders.first.onChanged!(30);
    sliders.last.onChanged!(50);
    await tester.pump();
    expect(values, (0, 0));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(values, (30, 50));
  });

  testWidgets('personal consumption offers quick shares and a custom portion', (
    tester,
  ) async {
    var share = 100;
    await tester.pumpWidget(
      localizedApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, change) => PercentageTile(
              title: 'My share',
              percent: share,
              onChanged: (v) => change(() => share = v),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('My share'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Half'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(share, 50);
    await tester.tap(find.text('My share'));
    await tester.pumpAndSettle();
    tester.widget<Slider>(find.byType(Slider)).onChanged!(37);
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(share, 37);
  });

  testWidgets('Settings hides Home caffeine across launches and restores it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final id = await repo.createCoffee(name: 'Test', roaster: '');
    await repo.createBrew(coffeeId: id, methodName: 'V60', doseGrams: 10);

    Future<void> launch() async {
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: const Locale('es'),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> toggle({required bool initiallyOn}) async {
      await tester.tap(find.byTooltip('Ajustes'));
      await tester.pumpAndSettle();
      final setting = find.byKey(const ValueKey('settings-home-caffeine'));
      await tester.ensureVisible(setting);
      expect(find.text('Mostrar cafeína en Inicio'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(setting).value, initiallyOn);
      await tester.tap(setting);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(setting).value, !initiallyOn);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
    }

    final caffeine = find.byKey(const ValueKey('home-caffeine'));
    final summary = find.byKey(const ValueKey('home-summary'));
    await launch();
    expect(caffeine, findsOneWidget);
    await toggle(initiallyOn: true);
    expect(caffeine, findsNothing);
    final grid = tester.widget<StatGrid>(summary);
    expect(grid.items.map((item) => item.label), [
      'Disponible',
      'Congelado',
      '7 días',
    ]);
    expect(grid.maxColumns, 3);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await launch();
    expect(summary, findsOneWidget);
    expect(caffeine, findsNothing);
    await toggle(initiallyOn: false);
    expect(caffeine, findsOneWidget);
    expect(tester.widget<StatGrid>(summary).maxColumns, 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'home counts more than three brews, saves a limit and opens the history',
    (tester) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final id = await repo.createCoffee(
        name: 'Test',
        roaster: '',
        initialGrams: 250,
      );
      final lot = (await repo.coffeeLots(id)).single;
      for (var i = 0; i < 4; i++) {
        await repo.createBrew(
          coffeeId: id,
          lotId: lot.id,
          doseGrams: 10,
          methodName: 'V60',
        );
      }
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: const Locale('es'),
        ),
      );
      await tester.pumpAndSettle();
      final tile = find.byKey(const ValueKey('home-caffeine'));
      expect(
        find.descendant(of: tile, matching: find.textContaining('360 mg')),
        findsOneWidget,
      );
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final limit = find.byKey(const ValueKey('caffeine-goal'));
      expect(find.text('Límite diario'), findsOneWidget);
      await tester.tap(limit);
      await tester.pumpAndSettle();
      expect(find.text('Límite diario de cafeína'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('caffeine-goal-input')),
        '230',
      );
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('230 mg'), findsOneWidget);
      final bar = find.descendant(
        of: limit,
        matching: find.byType(LinearProgressIndicator),
      );
      expect(
        tester.widget<LinearProgressIndicator>(bar).color,
        Theme.of(tester.element(limit)).colorScheme.error,
      );
      final slider = find.byKey(const ValueKey('caffeine-projection'));
      tester.widget<Slider>(slider).onChanged!(240);
      await tester.pump();
      expect(find.textContaining('180 mg'), findsOneWidget);
      final history = find.text('Historial de cafeína');
      await tester.scrollUntilVisible(
        history,
        160,
        scrollable: verticalScrollable(find.byType(ListView).last),
      );
      await tester.pumpAndSettle();
      await tester.tap(history);
      await tester.pumpAndSettle();
      expect(find.text('Medias diarias'), findsOneWidget);
      expect(find.textContaining('12 mg'), findsOneWidget);
      await tester.tap(find.byType(ExpansionTile).first);
      await tester.pumpAndSettle();
      expect(find.textContaining('90 mg'), findsNWidgets(4));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
}

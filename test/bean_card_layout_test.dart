import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  testWidgets(
    'a long variety scrolls independently and a long process expands',
    (tester) async {
      tester.view.physicalSize = const Size(320, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDatabase();
      addTearDown(db.close);
      const variety = 'Pink Bourbon, Chiroso, Caturra and Colombia';
      const process =
          'Natural Advanced Cofermented 120h Inoculated, '
          'double fermentation with passion fruit and slow drying';
      final id = await JournalRepository(db).createCoffeeWithComponents(
        name: 'La Primavera 07',
        roaster: 'Taller de Café',
        components: const [
          CoffeeComponentInput(
            country: 'Colombia',
            region: 'Pitalito, Huila',
            variety: variety,
            altitudeMeters: 1750,
            altitudeMaxMeters: 1850,
            process: process,
            producer: 'María Elena Rodríguez',
          ),
        ],
      );
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await tapBottomDestination(tester, 1);
      final card = find.byKey(ValueKey('bean-card-$id'));
      final altitude = find.text('1750–1850 m');
      final location = tester.getRect(altitude);
      final start = tester.getTopLeft(find.text(variety));
      expect(start.dy, location.top);
      final dragFrom = start + const Offset(36, 8);
      await tester.dragFrom(dragFrom, const Offset(-240, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text(variety)).dx, lessThan(start.dx));
      expect(tester.getRect(altitude), location);
      expect(find.byType(AlertDialog), findsNothing);
      await tester.dragFrom(dragFrom, const Offset(500, 0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text(variety)), start);
      expect(find.byType(BottomSheet), findsNothing);

      final collapsed = tester.getSize(card);
      expect(tester.widget<Text>(find.text(process)).maxLines, 2);
      await tester.tap(find.text(process));
      await tester.pumpAndSettle();
      expect(tester.getSize(card).height, greaterThan(collapsed.height));
      expect(tester.widget<Text>(find.text(process)).maxLines, isNull);
      await tester.tap(find.text(process));
      await tester.pumpAndSettle();
      expect(tester.getSize(card), collapsed);

      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 2;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(altitude).dy,
        greaterThan(tester.getBottomLeft(find.text(variety)).dy),
      );
      expect(tester.widget<Text>(find.text(process)).maxLines, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  for (final archived in [false, true]) {
    testWidgets(
      'short and long names align roast with ${archived ? 'archive date' : 'stock'}',
      (tester) async {
        tester.view.physicalSize = const Size(375, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final dispatcher = tester.binding.platformDispatcher;
        dispatcher.textScaleFactorTestValue = 1.15;
        addTearDown(dispatcher.clearTextScaleFactorTestValue);

        final db = memoryDatabase();
        addTearDown(db.close);
        final repo = JournalRepository(db);
        final now = DateTime.now();
        final roast = DateTime(now.year, now.month, now.day - 32);
        final cards = <Finder>[];
        for (final name in ['Short', 'Elida Estate – Loma – Gesha – Panama']) {
          final id = await repo.createCoffeeWithComponents(
            name: name,
            roaster: 'Kima Coffee',
            components: const [CoffeeComponentInput(country: 'Panama')],
            initialGrams: 50,
            roastDate: roast.toIso8601String().substring(0, 10),
            roastLevel: 'light',
            flavorProfile: 'very long tasting note, fresh fir, apple',
          );
          if (archived) {
            if (cards.isEmpty) {
              await repo.freezeCoffee(
                lotId: (await repo.coffeeLots(id)).single.id,
                grams: 50,
                frozenDate: roast.toIso8601String().substring(0, 10),
              );
            }
            await repo.setCoffeeArchived(
              id,
              archived: true,
              rating: cards.isEmpty ? 8.5 : null,
            );
          }
          cards.add(find.byKey(ValueKey('bean-card-$id')));
        }
        await tester.pumpWidget(
          HolyBeansApp(
            services: AppServices(database: db),
            initialLocale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();
        await tapBottomDestination(tester, 1);
        if (archived) {
          final tab = find.text('Archived (2)');
          await tester.ensureVisible(tab);
          await tester.pumpAndSettle();
          await tester.tap(tab);
          await tester.pumpAndSettle();
        }
        final offsets = <double>[];
        for (final card in cards) {
          Finder inside(Finder finder) =>
              find.descendant(of: card, matching: finder);
          final flame = inside(
            find.byIcon(Icons.local_fire_department_outlined),
          );
          final center = tester.getCenter(flame).dy;
          offsets.add(center - tester.getTopLeft(card).dy);
          expect(
            tester.getCenter(inside(find.textContaining('32 d'))).dy,
            center,
          );
          if (archived) {
            expect(inside(find.text('50 g')), findsNothing);
            expect(inside(find.text('0 g')), findsNothing);
            expect(
              tester.getCenter(inside(find.byIcon(Icons.archive_outlined))).dy,
              center,
            );
          } else {
            expect(tester.getCenter(inside(find.text('50 / 50 g'))).dy, center);
            expect(
              tester.getCenter(inside(find.text('very long tasting note'))).dy,
              tester.getCenter(inside(find.text('+2'))).dy,
            );
          }
        }
        expect(offsets.first, closeTo(offsets.last, 1));
        expect(
          tester.getSize(cards.first).height,
          closeTo(tester.getSize(cards.last).height, 1),
        );
        if (archived) {
          await tester.tap(find.byKey(const ValueKey('beans-view-menu')));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('bean-density-toggle')));
          await tester.pumpAndSettle();
          for (final card in cards) {
            expect(
              find.descendant(of: card, matching: find.textContaining('0 g')),
              findsNothing,
            );
            expect(
              find.descendant(
                of: card,
                matching: find.byType(LinearProgressIndicator),
              ),
              findsNothing,
            );
            expect(
              find.descendant(
                of: card,
                matching: find.byIcon(Icons.archive_outlined),
              ),
              findsOneWidget,
            );
          }
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  for (final archived in [false, true]) {
    testWidgets(
      'short and long names align stock and roast in ${archived ? 'archived' : 'available'} cards',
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
          expect(
            tester
                .getCenter(inside(find.text(archived ? '50 g' : '50 / 50 g')))
                .dy,
            center,
          );
          if (archived) {
            expect(
              tester.getCenter(inside(find.byIcon(Icons.archive_outlined))).dy,
              center,
            );
          } else {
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
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 10));
      },
    );
  }
}

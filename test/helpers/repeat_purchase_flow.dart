import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/core/app_services.dart';

Future<void> exerciseRepeatPurchase(WidgetTester tester, AppDatabase db) async {
  final repo = JournalRepository(db);
  final id = await repo.createCoffee(
    name: 'Original coffee',
    roaster: 'R',
    initialGrams: 250,
    paidPriceCents: 1200,
  );
  final a = (await repo.coffeeLots(id)).single;
  await repo.adjustStock(coffeeId: id, reason: 'correction', grams: 10);
  await tester.pumpWidget(
    HolyBeansApp(
      services: AppServices(database: db),
      initialLocale: const Locale('en'),
    ),
  );
  await tester.pumpAndSettle();
  final nav = tester.getRect(find.byType(NavigationBar));
  await tester.tapAt(Offset(nav.left + nav.width * 1.5 / 4, nav.center.dy));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Original coffee').first);
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('Add bag'));
  await tester.tap(find.text('Add bag'));
  await tester.pumpAndSettle();
  final fields = find.descendant(
    of: find.byType(AlertDialog),
    matching: find.byType(TextFormField),
  );
  await tester.enterText(fields.at(0), '300');
  await tester.enterText(fields.at(1), '16.50');
  await tester.tap(find.widgetWithText(FilledButton, 'Save'));
  await tester.pumpAndSettle();
  final lots = await repo.coffeeLots(id);
  expect(lots.length, 2);
  expect(lots.singleWhere((l) => l.id == a.id).remainingGrams, 10);
  final b = lots.singleWhere((l) => l.id != a.id);
  expect(b.remainingGrams, 300);
  expect(b.purchasePriceCents, 1650);
  expect(find.text('Bags'), findsOneWidget);
  final adjust = find.byKey(const ValueKey('adjust-stock'));
  await tester.ensureVisible(adjust);
  await tester.tap(adjust);
  await tester.pumpAndSettle();
  final source = find.byKey(const ValueKey('adjustment-source'));
  await tester.ensureVisible(source);
  await tester.tap(source);
  await tester.pumpAndSettle();
  await tester.tap(find.textContaining(bagCode(b.id)).last);
  await tester.pumpAndSettle();
  final grams = find.byKey(const ValueKey('adjustment-grams'));
  await tester.ensureVisible(grams);
  await tester.enterText(grams, '30');
  final save = find.byKey(const ValueKey('save-adjustment'));
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pumpAndSettle();
  expect((await repo.coffeeLot(a.id))!.remainingGrams, 10);
  expect((await repo.coffeeLot(b.id))!.remainingGrams, 270);
  expect(
    (await repo.stockAdjustments(id))
        .singleWhere((r) => r.reason == 'gift')
        .lotId,
    b.id,
  );
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 10));
}

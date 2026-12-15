import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/beans/bag_summary.dart';
import 'package:holybeans/ui/beans/coffee_details_sheet.dart';
import 'package:holybeans/ui/beans/freshness_widgets.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/flavor_note_chip.dart';
import 'package:holybeans/ui/core/monochrome_emoji.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  testWidgets('stock actions precede the shared forecast and coffee profile', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final now = DateTime.now();
    final id = await repo.createCoffeeWithComponents(
      name: 'Basha Bekele',
      roaster: 'Delicate',
      initialGrams: 125,
      paidPriceCents: 2400,
      shopUrl: 'https://example.com/coffee',
      roastDate: formatIsoCalendarDate(
        DateTime(now.year, now.month, now.day - 34),
      ),
      roastLevel: 'light',
      components: const [
        CoffeeComponentInput(
          region: 'Badigalo',
          country: 'Etiopía',
          altitudeMeters: 2300,
          producer: 'Basha Bekele',
        ),
      ],
      flavorProfile: 'blueberry, mango, lavender',
    );
    await tester.pumpWidget(
      HolyBeansApp(
        services: AppServices(database: db),
        initialLocale: const Locale('es'),
      ),
    );
    await tester.pumpAndSettle();
    await tapBottomDestination(tester, 1);
    await tester.tap(find.byKey(ValueKey('bean-card-$id')));
    await tester.pumpAndSettle();
    Finder inside(Finder finder) =>
        find.descendant(of: find.byType(CoffeeDetailsSheet), matching: finder);
    Rect label(String text) => tester.getRect(inside(find.text(text)));
    expect(inside(find.textContaining('·')), findsNothing);
    expect(inside(find.byKey(const ValueKey('detail-photo'))), findsNothing);
    expect(inside(find.text('Badigalo, Etiopía (2300 m)')), findsOneWidget);
    expect(label('Disponible').top, label('Tueste claro').top);
    final adjust = label('Ajustar peso');
    expect(adjust.top, greaterThan(label('125 de 125 g').bottom));
    expect(adjust.center.dy, label('Añadir bolsa').center.dy);
    expect(adjust.center.dy, label('Congelar').center.dy);
    expect(adjust.bottom, lessThan(label('Frescura').top));
    expect(inside(find.byType(FreshnessBar)), findsNWidgets(2));
    expect(
      inside(find.text('El café seguirá en buen estado unos 3 días más.')),
      findsOneWidget,
    );
    expect(inside(find.text('Congelador')), findsNothing);
    final chips = inside(find.byType(FlavorNoteChip));
    expect(chips, findsNWidgets(3));
    for (final note in ['arándano', 'mango', 'lavanda']) {
      expect(
        find.descendant(of: chips, matching: find.text(note)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: chips, matching: find.byType(MonochromeEmoji)),
      findsNWidgets(2),
    );
    final notes = tester.getRect(inside(find.byType(FlavorNotes)));
    expect(notes.top, greaterThan(label('Frescura').bottom));
    expect(notes.bottom, lessThan(label('Origen').top));
    expect(label('Origen').bottom, lessThan(label('Compra').top));
    expect(
      find.descendant(
        of: find.byType(CoffeePurchase),
        matching: find.text('Ver en la tienda'),
      ),
      findsOneWidget,
    );
    expect(label('Preparar con este café').bottom, lessThan(900));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });
}

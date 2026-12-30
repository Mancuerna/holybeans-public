import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/beans/bag_summary.dart';
import 'package:holybeans/ui/beans/coffee_detail_profile.dart';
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
  testWidgets(
    'origin and tasting notes lead into stock and a folded forecast',
    (tester) async {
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
            variety: 'Gesha',
            process: '168 h Anaerobic Natural',
            producer: 'Basha Bekele',
            farm: 'Bensa',
            harvest: 'Enero de 2025',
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
      final card = find.byKey(ValueKey('bean-card-$id'));
      expect(
        find.descendant(
          of: card,
          matching: find.byIcon(Icons.bubble_chart_outlined),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: card, matching: find.text('Proceso')),
        findsNothing,
      );
      final process = find.descendant(
        of: card,
        matching: find.text('168 h Anaerobic Natural'),
      );
      expect(
        tester.widget<Text>(process).semanticsLabel,
        'Proceso: 168 h Anaerobic Natural',
      );
      await tester.tap(card);
      await tester.pumpAndSettle();
      Finder inside(Finder finder) => find.descendant(
        of: find.byType(CoffeeDetailsSheet),
        matching: finder,
      );
      Rect label(String text) => tester.getRect(inside(find.text(text)));
      expect(inside(find.byIcon(Icons.bubble_chart_outlined)), findsOneWidget);
      expect(label('Variedad').top, lessThan(label('Proceso').top));
      expect(label('Proceso').top, lessThan(label('Productor').top));
      expect(label('Productor').top, lessThan(label('Finca').top));
      expect(label('Finca').top, lessThan(label('Cosecha').top));
      expect(label('Bensa').left, label('Gesha').left);
      expect(label('Enero de 2025').left, label('Gesha').left);
      expect(inside(find.text('Origen')), findsNothing);
      expect(label('Gesha').left, label('168 h Anaerobic Natural').left);
      expect(label('Variedad').left, label('Productor').left);
      expect(inside(find.byKey(const ValueKey('detail-photo'))), findsNothing);
      expect(inside(find.text('Badigalo, Etiopía · 2300 m')), findsOneWidget);
      expect(label('Disponible').top, label('Tueste claro').top);
      final adjust = label('Ajustar peso');
      expect(adjust.top, greaterThan(label('125 de 125 g').bottom));
      expect(adjust.center.dy, label('Añadir bolsa').center.dy);
      expect(adjust.center.dy, label('Congelar').center.dy);
      expect(adjust.bottom, lessThan(label('Frescura').top));
      expect(inside(find.byType(FreshnessBar)), findsNothing);
      await tester.ensureVisible(inside(find.text('Frescura')));
      await tester.tap(inside(find.text('Frescura')));
      await tester.pumpAndSettle();
      expect(inside(find.byType(FreshnessBar)), findsNWidgets(2));
      expect(
        inside(find.text('El café seguirá en buen estado unos 3 días más.')),
        findsOneWidget,
      );
      expect(inside(find.text('Congelador')), findsNothing);
      final flavors = inside(find.byType(FlavorNotes));
      await tester.ensureVisible(flavors);
      await tester.tap(flavors);
      await tester.pumpAndSettle();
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
      expect(notes.top, greaterThan(label('Enero de 2025').bottom));
      expect(notes.bottom, lessThan(label('Disponible').top));
      expect(label('Frescura').bottom, lessThan(label('Compra').top));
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
    },
  );

  testWidgets('a narrow blend keeps facts by origin and reveals hidden notes', (
    tester,
  ) async {
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('en'),
        home: const Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(2)),
            child: SingleChildScrollView(
              child: SizedBox(
                width: 280,
                child: CoffeeDetailProfile(
                  components: [
                    CoffeeComponent(
                      id: 'a',
                      coffeeId: 'blend',
                      position: 0,
                      country: 'Ecuador',
                      variety: 'Gesha',
                      farm: 'Soledad',
                      process: '  ',
                    ),
                    CoffeeComponent(
                      id: 'b',
                      coffeeId: 'blend',
                      position: 1,
                      country: 'Colombia',
                      process: 'Anaerobic natural',
                      producer: 'Rigoberto Herrera',
                      harvest: 'March 2025',
                    ),
                  ],
                  flavorProfile:
                      'pineapple, peach, plum, orange, chocolate, kiwi, tea',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    double top(String label) => tester.getTopLeft(find.text(label)).dy;
    expect(top('Variety'), lessThan(top('Gesha')));
    expect(top('Gesha'), lessThan(top('Soledad')));
    expect(top('Soledad'), lessThan(top('Colombia')));
    expect(top('Colombia'), lessThan(top('Process')));
    expect(top('Process'), lessThan(top('Anaerobic natural')));
    expect(top('Anaerobic natural'), lessThan(top('Producer')));
    expect(top('Rigoberto Herrera'), lessThan(top('Harvest')));
    expect(top('Harvest'), lessThan(top('March 2025')));
    final more = find.textContaining(RegExp(r'^\+\d+$'));
    await tester.ensureVisible(more);
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(more, findsNothing);
    expect(find.byType(FlavorNoteChip), findsNWidgets(7));
    expect(tester.takeException(), isNull);
  });
}

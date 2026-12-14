import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/label_output_preferences.dart';
import 'package:holybeans/data/preferences/share_template_settings.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/ui/labels/label_print_page.dart';

import 'fake_label_printer.dart';
import 'test_database.dart';
import 'ui_test_support.dart';

const coffee = Coffee(
  id: 'c',
  name: 'Café Sidama',
  roaster: 'Roaster',
  isFavorite: false,
  isDecaf: false,
  createdAtMs: 0,
  updatedAtMs: 0,
);
const lot = CoffeeLot(
  id: 'l',
  coffeeId: 'c',
  roastDate: '2026-10-20',
  createdAtMs: 0,
  updatedAtMs: 0,
);

class LabelPageFixture {
  final db = memoryDatabase();
  FakeLabelPrinter printer = FakeLabelPrinter();
  Future<void> dispose() async {
    printer.dispose();
    await db.close();
  }

  Future<void> mount(
    WidgetTester tester, {
    bool multiple = false,
    List<FrozenPortion> portions = const [],
    FrozenPortion? initialPortion,
    Map<LabelKind, String> defaults = const {},
    String locale = 'en',
    List<FakeLabelPrinter> others = const [],
    List<LabelTemplate> templates = const [],
    LabelOutputPreferences? outputPreferences,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        locale: Locale(locale),
        home: LabelPrintPage(
          coffee: coffee,
          components: const [],
          lots: [
            lot,
            if (multiple)
              const CoffeeLot(
                id: 'l2',
                coffeeId: 'c',
                roastDate: '2026-10-21',
                createdAtMs: 0,
                updatedAtMs: 0,
              ),
          ],
          portions: portions,
          initialPortion: initialPortion,
          defaults: defaults,
          templates: templates,
          settings: ShareTemplateSettings(db),
          printer: printer,
          outputPreferences: outputPreferences,
          otherPrinters: others,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
}

Future<void> reveal(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Future<void> openPanel(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_form.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/equipment/equipment_page.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  late AppDatabase db;
  late JournalRepository repo;
  late String espresso;
  late String coffee;
  setUp(() async {
    db = memoryDatabase();
    repo = JournalRepository(db);
    espresso = await repo.createMethod(name: 'Bambino', category: 'espresso');
    await repo.createMethod(name: 'V60', category: 'pourover');
    coffee = await repo.createCoffee(name: 'C', roaster: 'R');
    await repo.createBrew(
      coffeeId: coffee,
      methodName: 'Bambino',
      methodId: espresso,
      brewedAt: DateTime(2025, 2),
    );
  });
  tearDown(() => db.close());

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'only espresso offers reminders, full history and completion are visible on the card',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(375, 920));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final s = lookupAppLocalizations(const Locale('es'));
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          home: Scaffold(
            body: EquipmentPage(
              repository: repo,
              section: EquipmentSection.methods,
              onSectionChanged: (_) {},
              showArchived: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip(s.actions).last);
      expect(find.text(s.maintenanceTitle), findsNothing);
      await tester.tapAt(const Offset(2, 2));
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip(s.actions).first);
      await tap(tester, find.text(s.maintenanceTitle));
      await tap(tester, find.text(s.maintenanceAdd));
      await tester.enterText(
        find.widgetWithText(TextFormField, s.maintenanceName),
        'Lavar',
      );
      await tester.enterText(find.byKey(ValueKey(s.maintenanceBrews)), '2');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('maintenance-start')),
        150,
        scrollable: verticalScrollable(
          find.byKey(const ValueKey('form-fields')),
        ),
      );
      await tap(tester, find.byKey(const ValueKey('maintenance-start')));
      await tap(tester, find.text(s.maintenanceAll).last);
      await tap(tester, find.text(s.save));
      expect(find.text(s.maintenanceBrewsLeft(1)), findsOneWidget);
      await tap(tester, find.byType(BackButton));
      await tester.pumpAndSettle();
      await tap(tester, find.text('Lavar'));
      await tap(tester, find.text(s.maintenanceDone));
      await tester.enterText(find.widgetWithText(TextFormField, s.notes), 'Ok');
      await tap(tester, find.text(s.save));
      expect(find.textContaining('Ok'), findsOneWidget);
      expect(find.text(s.maintenanceUsage(0, 2)), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'marking maintenance done in a new brew leaves that brew in the next cycle',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final s = lookupAppLocalizations(const Locale('en'));
      await repo.maintenance.save(
        MaintenanceReminder(
          id: '',
          methodId: espresso,
          name: 'Clean',
          brewInterval: 1,
          brewWarning: 0,
          dayWarning: 0,
          enabled: true,
          createdMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      final coffees = await repo.allCoffees();
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('en'),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<BrewFormResult>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => BrewForm(
                    services: AppServices.forJournal(
                      repo,
                      parameterSettings: BrewParameterSettings(db),
                    ),
                    coffees: coffees,
                    initialCoffeeId: coffee,
                    initialMethodId: espresso,
                  ),
                ),
                child: const Text('Go'),
              ),
            ),
          ),
        ),
      );
      await tap(tester, find.text('Go'));
      expect(find.text(s.maintenanceDue), findsOneWidget);
      await tap(tester, find.text(s.maintenanceDone));
      await tap(tester, find.text(s.save).last);
      expect(find.text(s.maintenanceDue), findsNothing);
      await tap(tester, find.text(s.save));
      expect((await repo.maintenance.watch(espresso).first).single.brews, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
}

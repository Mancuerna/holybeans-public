import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/base_extraction_profiles.dart';
import 'package:holybeans/data/repositories/extraction_profile_repository.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/ui/profiles/profile_library_page.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // Load the shared asset outside the individual widget tests’ fake clocks.
  setUpAll(() async {
    await BaseExtractionProfiles.catalog;
  });

  testWidgets(
    'category filters intersect with search and clear independently',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = ExtractionProfileRepository(db);
      final recipe = ExtractionProfile.example(
        'a',
        'Test A',
      ).copyWith(style: 'Lever', roast: 'Medium', drink: 'Milk drinks');
      for (final p in [
        recipe,
        recipe.copyWith(id: 'b', name: 'Test B', style: 'Modern'),
        recipe.copyWith(id: 'c', name: 'Test C', roast: 'Light Roast'),
        recipe.copyWith(id: 'd', name: 'Test D', drink: 'Espresso'),
        recipe.copyWith(id: 'e', name: 'Another'),
      ]) {
        await repo.save(p);
      }
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('en'),
          home: ProfileLibraryPage(repository: repo),
        ),
      );
      await settleWithWorkers(tester);
      await tester.enterText(find.byType(TextField), 'test');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      for (final label in ['Lever', 'Medium Roast', 'Milk Drinks']) {
        final chip = find.widgetWithText(ChoiceChip, label);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text('Test A'), findsOneWidget);
      expect(
        tester
            .widget<ListView>(find.byType(ListView))
            .childrenDelegate
            .estimatedChildCount,
        1,
      );
      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clear filters'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListView>(find.byType(ListView))
            .childrenDelegate
            .estimatedChildCount,
        4,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final (language, label, query, instruction) in [
    ('en', 'Notes', 'filter grind', 'Place a paper filter'),
    ('es', 'Notas', 'molienda gruesa de filtro', 'Coloca un filtro de papel'),
  ]) {
    testWidgets('library finds and displays $language catalog instructions', (
      tester,
    ) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      await tester.pumpWidget(
        localizedApp(
          locale: Locale(language),
          home: ProfileLibraryPage(repository: ExtractionProfileRepository(db)),
        ),
      );
      await settleWithWorkers(tester);
      await tester.enterText(find.byType(TextField), query);
      await tester.pumpAndSettle();
      expect(find.text('Big Sur'), findsOneWidget);
      await tester.ensureVisible(find.text(label));
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.textContaining(instruction), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('tag search selects a protected base profile', (tester) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    String? selected;
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('es'),
        home: ProfileLibraryPage(
          repository: ExtractionProfileRepository(db),
          onUse: (p) async {
            selected = p.name;
          },
        ),
      ),
    );
    await settleWithWorkers(tester);
    await tester.enterText(find.byType(TextField), 'turbo');
    await tester.pumpAndSettle();
    expect(find.text('ExDos'), findsOneWidget);
    expect(find.text('Perfil base'), findsOneWidget);
    expect(find.text('Light Roast'), findsOneWidget);
    expect(find.text('Espresso'), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    expect(find.text('Duplicar'), findsOneWidget);
    expect(find.text('Editor de perfiles'), findsNothing);
    await tester.tapAt(const Offset(2, 2));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Usar en esta extracción'));
    await tester.tap(find.text('Usar en esta extracción'));
    await settleWithWorkers(tester);
    expect(selected, 'ExDos');
    await tester.pumpWidget(const SizedBox());
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/extraction_profile_repository.dart';
import 'package:holybeans/ui/profiles/profile_library_page.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

void main() {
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
    await tester.enterText(find.byType(TextField), 'modern');
    await tester.pumpAndSettle();
    expect(find.text('ExDos-v1'), findsOneWidget);
    expect(find.text('Perfil base'), findsOneWidget);
    expect(find.text('Medium'), findsOneWidget);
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
    expect(selected, 'ExDos-v1');
    await tester.pumpWidget(const SizedBox());
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';

import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

class _ShareCapture extends SharePlatform {
  ShareParams? params;

  @override
  Future<ShareResult> share(ShareParams params) async {
    this.params = params;
    return const ShareResult('target', ShareResultStatus.success);
  }
}

void main() {
  testWidgets(
    'shares the selected coffees across tabs in one importable file',
    (tester) async {
      final platform = SharePlatform.instance;
      final capture = _ShareCapture();
      SharePlatform.instance = capture;
      addTearDown(() => SharePlatform.instance = platform);
      final db = memoryDatabase();
      addTearDown(db.close);
      tester.view.physicalSize = const Size(400, 950);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = JournalRepository(db);
      final available = await repo.createCoffee(
        name: 'Alpha',
        roaster: 'North',
        roastLevel: 'light',
        initialGrams: 250,
      );
      await repo.freezeCoffee(
        lotId: (await repo.coffeeLots(available)).single.id,
        grams: 100,
        frozenDate: '2026-11-20',
      );
      final archived = await repo.createCoffee(
        name: 'Beta',
        roaster: 'South',
        initialGrams: 100,
      );
      await repo.setCoffeeArchived(archived, archived: true);
      final other = await repo.createCoffee(
        name: 'Other',
        roaster: 'North',
        roastLevel: 'light',
        initialGrams: 50,
      );
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await tapBottomDestination(tester, 1);
      final card = find.byKey(ValueKey('bean-card-$other'));
      final weight = find.descendant(
        of: card,
        matching: find.byIcon(Icons.inventory_2_outlined),
      );
      final roast = find.descendant(
        of: card,
        matching: find.byIcon(Icons.local_fire_department_outlined),
      );
      expect(tester.getCenter(roast).dy, tester.getCenter(weight).dy);
      await tester.tap(find.byKey(const ValueKey('beans-view-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Select coffees'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextButton>(
              find.ancestor(
                of: find.text('Share (0)'),
                matching: find.bySubtype<TextButton>(),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(find.text('Alpha'));
      await tester.pumpAndSettle();
      final tabs = tester
          .widget<TabBar>(find.byKey(const ValueKey('bean-tabs')))
          .controller!;
      tabs.animateTo(1);
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<CheckboxListTile>(
              find.widgetWithText(CheckboxListTile, 'Alpha'),
            )
            .value,
        isTrue,
      );
      tabs.animateTo(2);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share (2)'));
      await tester.pumpAndSettle();
      expect(find.byType(CheckboxListTile), findsNothing);
      final params = capture.params!;
      expect(params.fileNameOverrides!.single, endsWith('.holybeans'));
      final file = params.files!.single;
      expect(file.mimeType, beanFileMimeType);
      final imported = readBeans(utf8.decode(await file.readAsBytes()));
      expect(
        {for (final row in imported) row.bean.name: row.bean.bagGrams},
        {'Alpha': 250, 'Beta': 100},
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );
}

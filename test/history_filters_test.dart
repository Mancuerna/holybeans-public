import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/list_options_settings.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/beans/bean_card.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/test_database.dart';

void main() {
  setUpAll(() async => initializeDateFormatting('en_GB'));

  testWidgets('history words follow app language on an English device', (
    tester,
  ) async {
    tester.binding.platformDispatcher.localeTestValue = const Locale(
      'en',
      'GB',
    );
    addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);
    final db = memoryDatabase();
    addTearDown(db.close);
    final repository = JournalRepository(db);
    final coffee = await repository.createCoffee(
      name: 'Muestra',
      roaster: 'Test',
    );
    await repository.createBrew(
      coffeeId: coffee,
      methodName: 'V60',
      brewedAt: DateTime(2020, 12, 6, 9),
    );
    await tester.pumpWidget(
      HolyBeansApp(
        services: AppServices(database: db),
        initialLocale: const Locale('es'),
      ),
    );
    await tester.pumpAndSettle();
    final bar = tester.getRect(find.byType(NavigationBar));
    await tester.tapAt(Offset(bar.left + bar.width * 2.5 / 4, bar.center.dy));
    await tester.pumpAndSettle();
    expect(find.textContaining('Diciembre'), findsOneWidget);
    expect(find.text('Domingo 6'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
  testWidgets(
    'History filters combine, archived brews have their own button, and dates and unrated brews are handled',
    (tester) async {
      final database = memoryDatabase();
      // Keep all four cards built even when yesterday has its own month header.
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(database.close);
      tester.binding.platformDispatcher.localeTestValue = const Locale(
        'en',
        'GB',
      );
      addTearDown(tester.binding.platformDispatcher.clearLocaleTestValue);

      final repository = JournalRepository(database);
      final alphaId = await repository.createCoffee(
        name: 'Alpha Bean',
        roaster: 'Test roaster',
      );
      final betaId = await repository.createCoffee(
        name: 'Beta Bean',
        roaster: 'Test roaster',
      );
      final today = DateTime.now();
      final todayAtTen = DateTime(today.year, today.month, today.day, 10);
      final yesterdayAtTen = todayAtTen.subtract(const Duration(days: 1));
      await repository.createBrew(
        coffeeId: alphaId,
        methodName: 'V60',
        rating: 8.5,
        brewedAt: todayAtTen,
      );
      await repository.createBrew(
        coffeeId: betaId,
        methodName: 'V60',
        brewedAt: todayAtTen,
      );
      await repository.createBrew(
        coffeeId: alphaId,
        methodName: 'V60',
        rating: 7.5,
        brewedAt: todayAtTen,
      );
      final archivedId = await repository.createBrew(
        coffeeId: alphaId,
        methodName: 'Espresso',
        rating: 7.5,
        brewedAt: yesterdayAtTen,
      );
      await repository.setBrewArchived(archivedId, archived: true);

      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: database),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);

      expect(find.byType(Card), findsNWidgets(3));
      final archivedButton = find.byKey(
        const ValueKey('history-show-archived'),
      );
      expect(
        tester.widget<IconButton>(archivedButton).tooltip,
        'Show archived',
      );
      await tester.tap(archivedButton);
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNWidgets(4));
      expect(find.byKey(ValueKey('brew-card-$archivedId')), findsOneWidget);
      expect(
        tester.widget<IconButton>(archivedButton).tooltip,
        'Hide archived',
      );

      final filterButton = find.byKey(const ValueKey('history-filter-button'));
      expect(filterButton, findsOneWidget);
      expect(
        tester.widget<IconButton>(filterButton).tooltip,
        'Filters',
        reason: 'archived brews are not a filter',
      );
      await tester.tap(filterButton);
      await tester.pumpAndSettle();
      expect(find.text('Show archived'), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Filters'),
        ),
        findsOneWidget,
      );
      expect(
        find.text(
          'Unrated brews are excluded only when a minimum rating is set.',
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('history-date-filter')),
      );
      await tester.tap(find.byKey(const ValueKey('history-date-filter')));
      await tester.pumpAndSettle();
      final dayLabel = '${todayAtTen.day}';
      expect(find.text('Select start date'), findsOneWidget);
      await tester.tap(find.text(dayLabel).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Select end date'), findsOneWidget);
      await tester.tap(find.text(dayLabel).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();

      final expectedDate = formatRegionalDate(
        todayAtTen,
        const Locale('en', 'GB'),
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('$expectedDate – $expectedDate'),
        ),
        findsOneWidget,
      );
      // The active date also shows as a chip with a cross under the search.
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('history-active-date')),
          matching: find.text('$expectedDate – $expectedDate'),
        ),
        findsOneWidget,
      );
      expect(find.byType(Card), findsNWidgets(3));
      expect(
        tester.widget<IconButton>(filterButton).tooltip,
        '1 active filter',
      );

      await tester.ensureVisible(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byType(Card),
        findsNWidgets(4),
        reason: 'clearing the filters keeps the archived brews shown',
      );
      expect(find.text('No minimum'), findsOneWidget);
      expect(find.text('Any bean'), findsOneWidget);
      expect(find.text('View results'), findsOneWidget);
      expect(tester.widget<IconButton>(filterButton).tooltip, 'Filters');

      await tester.ensureVisible(
        find.byKey(const ValueKey('history-rating-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-rating-filter')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('8.5').last,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('8.5').last);
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsOneWidget);
      expect(find.text('Alpha Bean'), findsOneWidget);
      expect(find.text('Beta Bean'), findsNothing);

      await tester.ensureVisible(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Any bean'), findsOneWidget);
      expect(find.text('Any method'), findsOneWidget);
      expect(find.text('No minimum'), findsOneWidget);
      expect(find.text('View results'), findsOneWidget);

      await tester.ensureVisible(
        find.byKey(const ValueKey('history-bean-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-bean-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alpha Bean').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const ValueKey('history-method-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-method-filter')));
      await tester.pumpAndSettle();
      final field = find.byKey(const ValueKey('history-method-search'));
      await tester.enterText(field, 'v');
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 710);
      await tester.pumpAndSettle();
      final searchY = tester.getTopLeft(field).dy;
      expect(find.text('v'), findsOneWidget);
      await tester.enterText(field, 'unknown method');
      await tester.pumpAndSettle();
      expect(find.text('No matching methods.'), findsOneWidget);
      expect(tester.getTopLeft(field).dy, searchY);
      await tester.tap(find.byTooltip('Clear search').last);
      await tester.pumpAndSettle();
      expect(find.text('No matching methods.'), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.enterText(field, 'v6');
      await tester.pumpAndSettle();
      await tester.tap(find.text('V60').last);
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNWidgets(2));
      await tester.ensureVisible(
        find.byKey(const ValueKey('history-rating-filter')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-rating-filter')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('8.5').last,
        120,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.tap(find.text('8.5').last);
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsOneWidget);
      // The card, the sheet's bean choice and the active-filter chip.
      expect(find.text('Alpha Bean'), findsNWidgets(3));
      expect(find.text('Beta Bean'), findsNothing);

      await tester.ensureVisible(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('history-filter-sheet')),
          matching: find.text('Clear filters'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('View results'), findsOneWidget);
      expect(find.text('Any bean'), findsOneWidget);
      expect(find.text('Any method'), findsOneWidget);
      expect(find.text('No minimum'), findsOneWidget);
      final minRating = find.byKey(const ValueKey('history-rating-filter'));
      await tester.ensureVisible(minRating);
      await tester.pumpAndSettle();
      await tester.tap(minRating);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('View results'));
      await tester.pumpAndSettle();
      expect(
        find.byType(Card),
        findsNWidgets(3),
        reason: '0 still excludes the unrated brew',
      );
      expect(find.text('Beta Bean'), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets('Beans sort by name, recent brew, and known roast date', (
    tester,
  ) async {
    final database = memoryDatabase();
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(database.close);

    final repository = JournalRepository(database);
    final today = DateTime.now();
    final alphaId = await repository.createCoffee(
      name: 'Alpha Bean',
      roaster: 'Test roaster',
      roastDate: '2026-09-01',
    );
    final betaId = await repository.createCoffee(
      name: 'Beta Bean',
      roaster: 'Test roaster',
      roastDate: '2026-09-20',
    );
    await repository.createCoffee(name: 'Gamma Bean', roaster: 'Test roaster');
    final deltaId = await repository.createCoffee(
      name: 'Delta Bean',
      roaster: 'Test roaster',
    );
    await repository.setCoffeeArchived(deltaId, archived: true);
    await repository.createBrew(
      coffeeId: alphaId,
      methodName: 'V60',
      brewedAt: today.subtract(const Duration(days: 4)),
    );
    await repository.createBrew(
      coffeeId: betaId,
      methodName: 'Espresso',
      brewedAt: today.subtract(const Duration(days: 1)),
    );

    await tester.pumpWidget(
      HolyBeansApp(
        services: AppServices(database: database),
        initialLocale: const Locale('en'),
      ),
    );
    await tester.pumpAndSettle();
    await _openBeans(tester);

    expect(_visibleBeanNames(tester), [
      'Alpha Bean',
      'Beta Bean',
      'Gamma Bean',
    ]);
    expect(find.text('Show archived'), findsNothing);

    final sortButton = find.byKey(const ValueKey('bean-sort'));
    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    final sortItems = find.byType(SheetChoice);
    expect(sortItems, findsNWidgets(4));
    expect(tester.widget<SheetChoice>(sortItems.at(0)).selected, isTrue);
    await tester.tap(find.widgetWithText(SheetChoice, 'Most recently brewed'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_visibleBeanNames(tester), [
      'Beta Bean',
      'Alpha Bean',
      'Gamma Bean',
    ]);
    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Oldest first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_visibleBeanNames(tester), [
      'Alpha Bean',
      'Beta Bean',
      'Gamma Bean',
    ]);
    // Undated beans remain last in both directions.
    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Newest first'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_visibleBeanNames(tester), [
      'Beta Bean',
      'Alpha Bean',
      'Gamma Bean',
    ]);

    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    expect(tester.widget<SheetChoice>(sortItems.at(1)).selected, isTrue);
    await tester.tap(find.widgetWithText(SheetChoice, 'Roast date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(_visibleBeanNames(tester), [
      'Beta Bean',
      'Alpha Bean',
      'Gamma Bean',
    ]);

    await tester.tap(sortButton);
    await tester.pumpAndSettle();
    expect(tester.widget<SheetChoice>(sortItems.at(2)).selected, isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_visibleBeanNames(tester), isNot(contains('Delta Bean')));
    await tester.ensureVisible(find.text('Archived (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archived (1)'));
    await tester.pumpAndSettle();
    expect(_visibleBeanNames(tester), ['Delta Bean']);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets(
    'method navigation resets incompatible filters but not preferences',
    (tester) async {
      final database = memoryDatabase();
      addTearDown(database.close);
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = JournalRepository(database);
      final alphaId = await repository.createCoffee(
        name: 'Alpha Bean',
        roaster: 'Test roaster',
      );
      final betaId = await repository.createCoffee(
        name: 'Beta Bean',
        roaster: 'Test roaster',
      );
      final v60Id = await repository.createMethod(
        name: 'V60',
        category: 'pourover',
      );
      await repository.createMethod(name: 'Espresso', category: 'espresso');
      for (final (coffee, method, rating, archived) in [
        (alphaId, 'V60', 8.5, false),
        (betaId, 'V60', 7.5, false),
        (alphaId, 'V60', 6.5, true),
        (alphaId, 'Espresso', 7.5, false),
      ]) {
        final id = await repository.createBrew(
          coffeeId: coffee,
          methodId: method == 'V60' ? v60Id : null,
          methodName: method,
          rating: rating,
        );
        if (archived) await repository.setBrewArchived(id, archived: true);
      }
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: database),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await _openHistory(tester);
      await tester.enterText(find.byType(TextField).first, 'no matches');
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);
      await tester.tap(find.byKey(const ValueKey('history-filter-button')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('history-bean-filter')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Beta Bean').last);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(Card), findsNothing);

      final navigation = find.byType(NavigationBar);
      final bounds = tester.getRect(navigation);
      await tester.tapAt(
        Offset(bounds.left + bounds.width * 3.5 / 4, bounds.center.dy),
      );
      await tester.pumpAndSettle();
      final seeBrews = find.byKey(ValueKey('method-brews-$v60Id'));
      await tester.ensureVisible(seeBrews);
      await tester.pumpAndSettle();
      await tester.tap(seeBrews);
      await tester.pumpAndSettle();

      expect(find.byType(Card), findsNWidgets(3));
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        isEmpty,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('history-show-archived')),
            )
            .isSelected,
        isTrue,
      );
      expect(
        tester
            .widget<IconButton>(
              find.byKey(const ValueKey('history-filter-button')),
            )
            .tooltip,
        '1 active filter',
      );
      final options = await ListOptionsSettings(database).load();
      expect(options.showArchivedBrews, isFalse);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
}

Future<void> _openHistory(WidgetTester tester) async {
  final navigation = find.byType(NavigationBar);
  final bounds = tester.getRect(navigation);
  await tester.tapAt(
    Offset(bounds.left + bounds.width * 2.5 / 4, bounds.center.dy),
  );
  await tester.pumpAndSettle();
}

Future<void> _openBeans(WidgetTester tester) async {
  final navigation = find.byType(NavigationBar);
  final bounds = tester.getRect(navigation);
  await tester.tapAt(
    Offset(bounds.left + bounds.width * 1.5 / 4, bounds.center.dy),
  );
  await tester.pumpAndSettle();
}

List<String> _visibleBeanNames(WidgetTester tester) => tester
    .widgetList<BeanCard>(find.byType(BeanCard))
    .map((card) => card.coffee.name)
    .toList();

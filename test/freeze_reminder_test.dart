import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/data/services/freeze_reminders.dart';
import 'package:holybeans/data/services/journal_backup.dart';
import 'package:holybeans/data/services/rate_reminders.dart';
import 'package:holybeans/domain/freeze_reminder.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/beans/freeze_reminder_field.dart';
import 'package:holybeans/ui/core/app_services.dart';

import 'helpers/test_database.dart';

class _Notifications extends Fake implements RateReminders, FreezeReminders {
  bool permission = false;
  List<FreezeNotice> wanted = [];
  @override
  Future<bool> requestPermission() async => permission;
  @override
  Future<List<FreezeTarget>> reconcileFreeze(List<FreezeNotice> value) async {
    wanted = value;
    return muted;
  }

  List<FreezeTarget> muted = [];
  int hours = 24;
  @override
  Future<int> freezeHours() async => hours;
  @override
  Future<void> setFreezeHours(int value) async => hours = value;
}

void main() {
  test(
    'rest ends on a local calendar date across leap day and clock changes',
    () {
      expect(
        freezeReminderDate(DateTime(2028, 2, 28), 2),
        DateTime(2028, 3, 1, 10),
      );
      expect(
        freezeReminderDate(DateTime(2026, 3, 27), 3, pauseDays: 2),
        DateTime(2026, 4, 1, 10),
      );
      expect(freezeReminderDate(null, 5), isNull);
      expect(freezeReminderDate(DateTime(2026), 0), isNull);
      const target = (coffee: 'a/b', lot: 'a ?%', due: 123);
      expect(parseFreezePayload(freezePayload(target)), target);
      expect(parseFreezePayload('regular-brew-id'), isNull);
    },
  );
  test(
    'partial and full freezing, archive and backup preserve the bag choice',
    () async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final c = await repo.createCoffeeEntry(
        name: 'Coffee',
        roaster: 'R',
        components: [],
        roastDate: '2026-03-01',
        restDays: 7,
        initialGrams: 200,
        freezeReminder: true,
      );
      final original = (await repo.coffeeLots(c.id)).single;
      await repo.coffees.saveBag(
        c.id,
        requestId: 'other',
        roastDate: '2026-03-03',
        purchaseDate: null,
        grams: 100,
        priceCents: null,
      );
      Future<List<String>> scheduled() async => [
        for (final (_, lot) in await repo.coffees.watchFreezeReminders().first)
          lot.id,
      ];
      expect(await scheduled(), [original.id]);
      final saved = await JournalBackup(db).exportJson();
      final portion = await repo.freezer.freezeCoffee(
        lotId: original.id,
        grams: 100,
        frozenDate: '2026-03-10',
      );
      expect(await scheduled(), [original.id]);
      await repo.freezer.freezeCoffee(
        lotId: original.id,
        grams: 100,
        frozenDate: '2026-03-10',
      );
      expect(await scheduled(), isEmpty);
      await repo.freezer.thawCoffee(portion, 25);
      expect(await scheduled(), isEmpty);
      expect((await repo.coffeeLot(original.id))!.freezeReminder, isFalse);
      await JournalBackup(db).restoreJson(saved);
      expect(await scheduled(), [original.id]);
      await repo.setCoffeeArchived(c.id, archived: true);
      expect(await scheduled(), isEmpty);
      await repo.setCoffeeArchived(c.id, archived: false);
      expect(await scheduled(), [original.id]);
    },
  );
  testWidgets(
    'a notification opens only its bag and cancelling preserves stock',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final c = await repo.createCoffeeEntry(
        name: 'Coffee',
        roaster: 'R',
        components: [],
        roastDate: '2026-02-01',
        restDays: 2,
        initialGrams: 100,
      );
      final other = await repo.coffees.saveBag(
        c.id,
        requestId: 'second',
        roastDate: '2026-03-01',
        purchaseDate: null,
        grams: 50,
        priceCents: null,
        freezeReminder: true,
      );
      final service = _Notifications();
      final open = ValueNotifier<String?>(null);
      addTearDown(open.dispose);
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(
            database: db,
            reminders: service,
            openRate: open,
          ),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      expect(service.wanted.single.target.lot, other);
      final originalTap = freezePayload(service.wanted.single.target);
      open.value = originalTap;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('freeze-grams')), findsOneWidget);
      expect((await repo.coffeeLot(other))!.remainingGrams, 50);
      Navigator.of(tester.element(find.text('Freeze coffee').last)).pop();
      await tester.pumpAndSettle();
      expect((await repo.coffeeLot(other))!.remainingGrams, 50);
      await repo.coffees.saveBag(
        c.id,
        previous: await repo.coffeeLot(other),
        requestId: 'edit',
        roastDate: '2026-03-08',
        purchaseDate: null,
        grams: 50,
        priceCents: null,
      );
      await tester.pumpAndSettle();
      expect(freezePayload(service.wanted.single.target), isNot(originalTap));
      await repo.coffees.muteFreezeReminder(parseFreezePayload(originalTap)!);
      expect((await repo.coffeeLot(other))!.freezeReminder, isTrue);
      open.value = originalTap;
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('freeze-grams')), findsNothing);
      expect(
        find.byKey(const ValueKey('brew-with-bean-button')),
        findsOneWidget,
      );
      service.muted = [service.wanted.single.target];
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect((await repo.coffeeLot(other))!.freezeReminder, isFalse);
      expect(service.wanted, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
  testWidgets(
    'notification settings show the current interval and save it without requesting permission',
    (tester) async {
      final db = memoryDatabase();
      addTearDown(db.close);
      final service = _Notifications();
      await tester.pumpWidget(
        HolyBeansApp(
          services: AppServices(database: db, reminders: service),
          initialLocale: const Locale('en'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Settings'));
      await tester.pumpAndSettle();
      final settings = find.byKey(const ValueKey('settings-notifications'));
      await tester.tap(settings);
      await tester.pumpAndSettle();
      Finder chip(int hours) => find.byKey(ValueKey('freeze-hours-$hours'));
      expect(tester.widget<ChoiceChip>(chip(24)).selected, isTrue);
      for (final hours in [4, 8, 12, 48, 0]) {
        await tester.ensureVisible(chip(hours));
        await tester.tap(chip(hours));
        await tester.pumpAndSettle();
        expect(find.text('Could not save'), findsNothing);
        expect(service.hours, hours);
        expect(tester.widget<ChoiceChip>(chip(hours)).selected, isTrue);
      }
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(settings);
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(chip(0)).selected, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets('enabling asks for permission, disabling needs none', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final service = _Notifications();
    var enabled = false;
    await tester.pumpWidget(
      AppServicesScope(
        services: AppServices(database: db, reminders: service),
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: StatefulBuilder(
              builder: (context, update) => FreezeReminderField(
                roast: DateTime.now(),
                days: 2,
                enabled: enabled,
                onChanged: (v) => update(() => enabled = v),
              ),
            ),
          ),
        ),
      ),
    );
    final field = find.byKey(const ValueKey('bag-freeze-reminder'));
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(enabled, isFalse);
    service.permission = true;
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(enabled, isTrue);
    service.permission = false;
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(enabled, isFalse);
  });
}

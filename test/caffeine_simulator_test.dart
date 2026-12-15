import 'dart:ui' show SemanticsAction;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/preferences/caffeine_settings.dart';
import 'package:holybeans/data/repositories/journal_queries.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/caffeine.dart';
import 'package:holybeans/domain/caffeine_timeline.dart';
import 'package:holybeans/ui/caffeine/caffeine_chart.dart';
import 'package:holybeans/ui/caffeine/caffeine_page.dart';
import 'package:holybeans/ui/caffeine/caffeine_view.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/monochrome_emoji.dart';

import 'helpers/chart_paints.dart';
import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

class _Settings implements CaffeineSettings {
  int minute = 0;
  @override
  Future<int> load() async => minute;
  @override
  Future<void> save(int value) async => minute = value;
}

void main() {
  testWidgets('the shaded half-life range follows the cursor and simulation', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 14, 12);
    final log = CaffeineLog([
      CaffeineDrink(
        at: now.subtract(const Duration(hours: 6)),
        method: 'Espresso',
        coffee: 'A',
        dose: 18.75,
        percent: 100,
        amount: const Caffeine(100, 150, 200),
      ),
    ], now);
    Future<void> show(double extra) async {
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          home: Scaffold(
            body: CaffeineChart(CaffeineTimeline(log, 22 * 60, extraMg: extra)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(0);
    expect(find.text(caffeineMg(53)), findsOneWidget);
    expect(find.text('Semivida de 2 a 8 h · 19–89 mg'), findsOneWidget);
    final curve = find.byKey(const ValueKey('caffeine-curve'));
    final size = tester.getSize(curve);
    // At 18:00 (three quarters of the day), the envelope spans 2–53 mg.
    // The 150 mg dose puts the top grid line at 160 mg.
    Offset atSix(double mg) => Offset(
      36 + (size.width - 42) * .75,
      size.height - 24 - (size.height - 55) * mg / 160,
    );
    expect(
      tester.renderObject<RenderBox>(curve),
      paints..something((method, args) {
        if (method != #drawPath) return false;
        final path = args.first as Path;
        return path.contains(atSix(40)) &&
            !path.contains(atSix(60)) &&
            !path.contains(atSix(1));
      }),
    );
    final slider = find.byKey(const ValueKey('caffeine-projection'));
    tester.widget<Slider>(slider).onChanged!(360);
    await tester.pump();
    expect(find.textContaining('2–53 mg'), findsOneWidget);
    expect(
      find.semantics.byAction(SemanticsAction.increase).evaluate().single.value,
      contains('2–53 mg'),
    );
    await show(100);
    expect(
      find.textContaining('Con otro café · Semivida de 2 a 8 h · 119–189 mg'),
      findsOneWidget,
    );
    tester.widget<Slider>(slider).onChanged!(-420);
    await tester.pump();
    expect(find.textContaining('Semivida'), findsNothing);
  });

  testWidgets('cursor retains the projection until the scenario changes', (
    tester,
  ) async {
    final log = CaffeineLog([], DateTime(2026, 12, 14, 12));
    Future<void> show(double extra) async {
      await tester.pumpWidget(
        localizedApp(
          home: Scaffold(
            body: CaffeineChart(CaffeineTimeline(log, 22 * 60, extraMg: extra)),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await show(80);
    final curve = find.byKey(const ValueKey('caffeine-curve'));
    final slider = find.byKey(const ValueKey('caffeine-projection'));
    final paints = await countChartPaints(tester, curve, () async {
      for (var i = 1; i <= 100; i++) {
        tester.widget<Slider>(slider).onChanged!(i * 5.0);
        await tester.pump();
      }
    });
    expect(paints, (background: 0, live: 100));
    expect(tester.widget<Slider>(slider).value, 500);
    final replacement = await countChartPaints(tester, curve, () => show(0));
    expect(replacement.background, greaterThan(0));
    expect(tester.widget<Slider>(slider).value, 0);
  });

  testWidgets('history skips minute ticks but follows database writes', (
    tester,
  ) async {
    final db = memoryDatabase();
    addTearDown(db.close);
    final repo = JournalRepository(db);
    final coffee = await repo.createCoffee(name: 'Coffee', roaster: 'Test');
    final now = DateTime(2026, 12, 15, 12);
    final logs = <CaffeineLog>[];
    await tester.pumpWidget(
      localizedApp(
        home: CaffeineView(
          queries: JournalQueries(repo),
          history: true,
          now: now,
          builder: (_, log, _) {
            if (log != null) logs.add(log);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(logs.last.today.drinks, isEmpty);
    final before = logs.length;
    await tester.pump(const Duration(minutes: 3));
    expect(logs, hasLength(before));
    await repo.createBrew(
      coffeeId: coffee,
      methodName: 'V60',
      brewedAt: now,
      doseGrams: 10,
    );
    await tester.pumpAndSettle();
    expect(logs.last.today.total.mg, 90);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('the time slider and curve follow each drag in the same frame', (
    tester,
  ) async {
    final now = DateTime(2026, 12, 14, 12);
    final timeline = CaffeineTimeline(CaffeineLog([], now), 22 * 60);
    await tester.pumpWidget(
      localizedApp(home: Scaffold(body: CaffeineChart(timeline))),
    );
    final slider = find.byKey(const ValueKey('caffeine-projection'));
    final curve = find.byKey(const ValueKey('caffeine-curve'));
    final plot = tester.getRect(curve);
    final center = tester.getCenter(slider);
    // The timeline spans midnight to midnight, with noon at its midpoint.
    final start = plot.left + 36;
    final width = plot.right - 6 - start;
    final gesture = await tester.startGesture(
      Offset(start + width / 2, center.dy),
    );
    await tester.pump(const Duration(milliseconds: 150));
    for (final fraction in [.75, .25]) {
      final x = start + width * fraction;
      await gesture.moveTo(Offset(x, center.dy));
      await tester.pump();
      expect(tester.widget<Slider>(slider).value, (fraction - .5) * 1440);
      // Slider paints in track coordinates. The curve includes its axis labels.
      expect(
        tester.renderObject<RenderBox>(slider),
        paints..circle(x: width * fraction),
      );
      expect(
        tester.renderObject<RenderBox>(curve),
        paints..something(
          (method, arguments) =>
              method == #drawCircle &&
              (arguments.first as Offset).dx == x - plot.left,
        ),
      );
    }
    await gesture.up();
    await tester.tapAt(Offset(start + width * .75, center.dy));
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 360);
    tester.semantics.increase(
      find.semantics.byAction(SemanticsAction.increase),
    );
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 365);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(tester.widget<Slider>(slider).value, 360);
  });

  testWidgets(
    'compare a favourite, change it and clear without writing a brew',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDatabase();
      addTearDown(db.close);
      final repo = JournalRepository(db);
      final queries = JournalQueries(repo);
      final settings = _Settings();
      final now = DateTime(2026, 12, 14, 20);
      final id = await repo.createCoffee(
        name: 'Guji',
        roaster: '',
        initialGrams: 250,
      );
      final method = await repo.createMethod(name: 'V60', category: 'pourover');
      final lot = (await repo.coffeeLots(id)).single;
      final brew = await repo.createBrew(
        coffeeId: id,
        lotId: lot.id,
        methodId: method,
        doseGrams: 16,
        methodName: 'V60',
        brewedAt: now.subtract(const Duration(hours: 4)),
      );
      await repo.setBrewFavorite(brew, favorite: true);
      await tester.pumpWidget(
        localizedApp(
          theme: AppTheme.light(),
          locale: const Locale('en'),
          home: CaffeinePage(
            queries: queries,
            saveGoal: (_) async {},
            now: now,
            openSettings: () async => settings,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Tomorrow'), findsOneWidget);
      expect(
        tester
            .widgetList<MonochromeEmoji>(find.byType(MonochromeEmoji))
            .map((e) => e.glyph),
        unorderedEquals(['☕', '⚡', '🌙', '🚦', '🔮']),
      );
      final graph = find.byKey(const ValueKey('caffeine-curve'));
      await tester.drag(graph, const Offset(-75, 0));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Slider>(find.byKey(const ValueKey('caffeine-projection')))
            .value,
        lessThan(0),
      );
      await tester.tap(find.widgetWithText(TextButton, 'Now'));
      await tester.pumpAndSettle();

      Future<void> press(Finder target) async {
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await press(find.byKey(const ValueKey('caffeine-simulate')));
      expect(find.text('Favourite recipes'), findsOneWidget);
      final readings = tester
          .widgetList<MonochromeEmoji>(
            find.descendant(
              of: find.byType(BottomSheet),
              matching: find.byType(MonochromeEmoji),
            ),
          )
          .map((e) => (e.glyph, e.semanticLabel));
      expect(
        readings,
        containsAll([('☕', 'In the cup'), ('🌙', 'At bedtime')]),
      );
      expect(readings.every((e) => e.$2 != null), isTrue);
      await press(find.text('50%'));
      await tester.enterText(find.byType(TextField), 'guj');
      await tester.pumpAndSettle();
      await press(find.text('Guji'));
      final comparison = find.byKey(const ValueKey('caffeine-comparison'));
      expect(
        tester.widget<Text>(comparison).data,
        '${caffeineMg(36)} → ${caffeineMg(72)}',
      );
      expect(
        tester
            .widget<CaffeineChart>(find.byType(CaffeineChart))
            .timeline
            .log
            .today
            .total
            .mg,
        144,
      );
      await press(find.text('Change coffee'));
      await press(find.text('100%'));
      await tester.scrollUntilVisible(
        find.text('Espresso'),
        180,
        scrollable: verticalScrollable(find.byType(BottomSheet)),
      );
      await press(find.text('Espresso'));
      expect(
        tester.widget<Text>(comparison).data,
        '${caffeineMg(36)} → ${caffeineMg(108)}',
      );
      await press(find.byTooltip('Clear simulation'));
      expect(comparison, findsNothing);
      expect((await repo.coffeeLot(lot.id))!.remainingGrams, 234);
      expect((await queries.watchCaffeine().first).single.amount!.mg, 144);
      await press(find.byKey(const ValueKey('caffeine-bedtime')));
      expect(find.byType(TimePickerDialog), findsOneWidget);
      Navigator.of(tester.element(find.byType(TimePickerDialog)))
          .pop(const TimeOfDay(hour: 22, minute: 15));
      await tester.pumpAndSettle();
      expect(settings.minute, 22 * 60 + 15);
      expect(
        tester
            .widget<CaffeineChart>(find.byType(CaffeineChart))
            .timeline
            .bedtime,
        DateTime(2026, 12, 14, 22, 15),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );

  testWidgets(
    'empty journal offers examples on a narrow phone with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final db = memoryDatabase();
      addTearDown(db.close);
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          theme: AppTheme.dark(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.7)),
            child: child!,
          ),
          home: CaffeinePage(
            queries: JournalQueries(JournalRepository(db)),
            saveGoal: (_) async {},
            now: DateTime(2026, 12, 14, 22, 59),
            openSettings: () async => _Settings(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.byKey(const ValueKey('caffeine-simulate'));
      await tester.scrollUntilVisible(
        button,
        180,
        scrollable: verticalScrollable(find.byType(ListView)),
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      final example = find.text('Descafeinado');
      await tester.scrollUntilVisible(
        example,
        200,
        scrollable: verticalScrollable(find.byType(BottomSheet)),
      );
      await tester.tap(example);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('caffeine-comparison')),
        -160,
        scrollable: verticalScrollable(find.byType(ListView)),
      );
      expect(find.text('Simulación'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 10));
    },
  );
}

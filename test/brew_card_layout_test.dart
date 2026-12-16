import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/ui/brews/brew_card.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';

import 'helpers/ui_test_support.dart';

class _Actions extends Fake
    implements JournalRead, JournalNavigation, JournalCommands {
  _Actions(this.hiddenParameters);

  @override
  final Set<BrewParameter> hiddenParameters;
  @override
  List<BrewMethod> get methods => const [
    BrewMethod(id: 'filter', name: 'Origami S', category: 'pourover'),
    BrewMethod(id: 'espresso', name: 'Meticulous', category: 'espresso'),
  ];
}

const _names = ['Yunlan Estate', 'Blackberry Dust', 'La Esmeralda – Honduras'];

Future<void> _pumpCards(
  WidgetTester tester, {
  double width = 384,
  double scale = 1,
  Set<BrewParameter> hidden = const {},
  String process = 'Natural',
}) async {
  tester.view.physicalSize = Size(width, 1800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.textScaleFactorTestValue = scale;
  addTearDown(dispatcher.clearTextScaleFactorTestValue);
  final actions = _Actions(hidden);
  final data = JournalData(
    lots: const [],
    coffees: [
      for (final (i, name) in _names.indexed)
        Coffee(
          id: '$i',
          name: name,
          roaster: const ['People Possession', 'DAK', 'Kima Coffee'][i],
          isFavorite: false,
          isDecaf: false,
          createdAtMs: 0,
          updatedAtMs: 0,
        ),
    ],
    components: [
      for (var i = 0; i < 3; i++)
        CoffeeComponent(
          id: '$i',
          coffeeId: '$i',
          position: 0,
          process: process,
        ),
    ],
    brews: [
      for (var i = 0; i < 3; i++)
        Brew(
          id: '$i',
          coffeeId: '$i',
          methodId: i == 0 ? 'filter' : 'espresso',
          methodName: i == 0 ? 'Origami S' : 'Meticulous',
          doseGrams: i == 0 ? 16.6 : 18,
          waterGrams: const [286.2, null, 55.0][i],
          beverageGrams: i == 0 ? 245 : 49.8,
          grinderName: i == 0 ? 'Lagom 01' : 'Lagom Casa',
          grindSetting: i == 0 ? '7.5' : '9.0',
          waterProfileName: const ['Bezoya', 'Lanjarón', '  '][i],
          profileName: i == 1 ? 'Blooming Espresso' : null,
          timeSeconds: i == 0 ? 150 : 87,
          rating: const <double?>[7.5, 7, null][i],
          archivedAtMs: i == 0 ? 1 : null,
          brewedAtMs: DateTime(
            2026,
            12,
            14,
            11 - i * 2,
            52 - i * 21,
          ).millisecondsSinceEpoch,
          isFavorite: false,
          isPreGround: false,
          recipientIsPortafilter: false,
          createdAtMs: 0,
          updatedAtMs: 0,
        ),
    ],
  );
  await tester.pumpWidget(
    localizedApp(
      locale: const Locale('es'),
      theme: AppTheme.light(),
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              for (final brew in data.brews)
                BrewCard(
                  brew: brew,
                  data: data,
                  showDate: false,
                  actions: JournalActions(
                    read: actions,
                    navigation: actions,
                    commands: actions,
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Match the production widths, including tabular figures.
    await (FontLoader(AppTheme.text)
          ..addFont(rootBundle.load('assets/fonts/IBMPlexSans-Regular.ttf'))
          ..addFont(rootBundle.load('assets/fonts/IBMPlexSans-Bold.ttf')))
        .load();
    await (FontLoader(AppTheme.condensed)..addFont(
          rootBundle.load('assets/fonts/IBMPlexSansCondensed-SemiBold.ttf'),
        ))
        .load();
  });

  Finder card(int index) => find.byKey(ValueKey('brew-card-$index'));
  Finder inside(int index, Finder target) =>
      find.descendant(of: card(index), matching: target);

  for (final (width, scale) in [
    (384.0, 1.0),
    (360.0, 1.0),
    (320.0, 1.0),
    (384.0, 1.3),
    (320.0, 1.5),
    (384.0, 2.0),
  ]) {
    testWidgets('brew columns align at $width and ${scale}x', (tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.alwaysUse24HourFormatTestValue = width != 384;
      addTearDown(dispatcher.clearAlwaysUse24HourTestValue);
      await _pumpCards(tester, width: width, scale: scale);
      Offset relative(int i, Finder target) =>
          tester.getTopLeft(inside(i, target)) - tester.getTopLeft(card(i));
      for (final finder in [
        find.byIcon(Icons.access_time),
        find.byIcon(Icons.more_vert),
      ]) {
        final anchor = relative(0, finder);
        expect(relative(1, finder), within(distance: .5, from: anchor));
        expect(relative(2, finder), within(distance: .5, from: anchor));
      }
      final star = find.byIcon(Icons.star_rounded);
      expect(relative(1, star), within(distance: .5, from: relative(0, star)));
      for (final i in [1, 2]) {
        expect(
          relative(i, find.text(_names[i])).dy,
          closeTo(relative(0, find.text(_names[0])).dy, .5),
        );
        for (final label in ['Ratio', 'Duración']) {
          expect(
            relative(i, find.text(label)).dx,
            closeTo(relative(0, find.text(label)).dx, .5),
          );
        }
      }
      expect(inside(2, find.byIcon(Icons.star_rounded)), findsNothing);
      expect(find.byIcon(Icons.archive_outlined), findsOneWidget);
      final roaster = tester.getCenter(find.text('People Possession'));
      final clock = tester.getCenter(inside(0, find.byIcon(Icons.access_time)));
      if (width >= 360 && scale == 1) {
        expect(roaster.dy, closeTo(clock.dy, .5));
      } else {
        expect(roaster.dy, greaterThan(clock.dy));
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'labels follow the output and optional facts respect hidden fields',
    (tester) async {
      await _pumpCards(tester);
      expect(inside(0, find.text('Dosis → Agua')), findsOneWidget);
      expect(inside(0, find.text('16.6 g → 286.2 g')), findsOneWidget);
      expect(inside(1, find.text('Dosis → Bebida')), findsOneWidget);
      expect(inside(1, find.text('18 g → 49.8 g')), findsOneWidget);
      expect(inside(2, find.text('18 g → 49.8 g')), findsOneWidget);
      expect(inside(1, find.text('1:2.8')), findsOneWidget);
      expect(find.text('Bezoya'), findsOneWidget);
      expect(find.text('Lanjarón'), findsOneWidget);
      expect(find.text('Blooming Espresso'), findsOneWidget);
      expect(find.byIcon(Icons.water_drop_outlined), findsNWidgets(2));
      expect(find.byIcon(Icons.timer_outlined), findsNothing);
      expect(
        tester.getSize(card(2)).height,
        lessThan(tester.getSize(card(1)).height),
      );
      await _pumpCards(
        tester,
        hidden: const {
          BrewParameter.profile,
          BrewParameter.waterProfile,
          BrewParameter.rating,
          BrewParameter.ratio,
          BrewParameter.beverage,
        },
      );
      expect(find.byIcon(Icons.water_drop_outlined), findsNothing);
      expect(find.byIcon(Icons.star_rounded), findsNothing);
      expect(find.text('Blooming Espresso'), findsNothing);
      expect(find.text('Ratio'), findsNothing);
      expect(inside(1, find.text('Dosis')), findsOneWidget);
      expect(inside(1, find.text('18 g')), findsOneWidget);
      expect(inside(1, find.text('1:27')), findsOneWidget);
    },
  );

  testWidgets('a long process expands without opening the brew', (
    tester,
  ) async {
    const process =
        'Natural, extended anaerobic fermentation in sealed tanks followed by slow drying on raised beds in the shade';
    await _pumpCards(tester, process: process);
    final label = inside(0, find.text(process));
    expect(tester.widget<Text>(label).maxLines, 2);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(label).maxLines, isNull);
    await tester.tap(label);
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(label).maxLines, 2);
  });
}

// Run explicitly with flutter test tool/store/render_test.dart.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/repositories/journal_repository.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/main.dart';
import 'package:holybeans/ui/brews/brew_timer.dart';
import 'package:holybeans/ui/core/app_services.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/profiles/profile_guide_page.dart';
import 'package:image/image.dart' as img;
import 'package:intl/date_symbol_data_local.dart';

import '../../test/helpers/test_database.dart';
import '../../test/helpers/ui_test_support.dart';
import 'art.dart';

Future<void> seed(JournalRepository repo, bool es) async {
  final today = DateUtils.dateOnly(DateTime.now());
  final washed = es ? 'Lavado' : 'Washed';
  final coffees = [
    ('La Primavera', 'Loma Alta', 'Colombia', 'Huila', 'Caturra', washed, 19),
    (
      'Bensa',
      'Nube',
      es ? 'Etiopía' : 'Ethiopia',
      'Sidama',
      '74158',
      'Natural',
      16,
    ),
    ('Las Brisas', 'Loma Alta', 'Costa Rica', 'Tarrazú', 'Catuai', 'Honey', 12),
    ('Kiamabara', 'Nube', es ? 'Kenia' : 'Kenya', 'Nyeri', 'SL28', washed, 6),
  ];
  final espresso = await repo.createMethod(
    name: 'Espresso',
    category: 'espresso',
  );
  final filter = await repo.createMethod(name: 'V60', category: 'pourover');
  final ids = <String>[];
  String date(int days) =>
      today.subtract(Duration(days: days)).toIso8601String().split('T').first;
  for (final (name, roaster, country, region, variety, process, days)
      in coffees) {
    ids.add(
      await repo.createCoffee(
        name: name,
        roaster: roaster,
        country: country,
        region: region,
        variety: variety,
        process: process,
        initialGrams: 250,
        roastDate: date(days),
        paidPriceCents: 1200 + 25 * days,
      ),
    );
  }
  const brewDays = [
    0,
    1,
    1,
    2,
    2,
    2,
    3,
    4,
    4,
    5,
    6,
    6,
    6,
    7,
    8,
    8,
    9,
    10,
    10,
    11,
    12,
    12,
    13,
  ];
  for (var i = brewDays.length - 1; i >= 0; i--) {
    final days = brewDays[i];
    final coffee = ids[i % (days >= 9 ? 2 : 3)];
    final lot = (await repo.coffeeLots(coffee)).single.id;
    final shot = i.isEven;
    await repo.createBrew(
      coffeeId: coffee,
      lotId: lot,
      methodId: shot ? espresso : filter,
      methodName: shot ? 'Espresso' : 'V60',
      grinderName: 'K6',
      grindSetting: shot ? '32' : '87',
      doseGrams: shot ? 18 : 15,
      beverageGrams: shot ? 38 : null,
      waterGrams: shot ? null : 250,
      temperatureC: shot ? 93 : 95,
      timeSeconds: (shot ? 28 : 172) + i % 5,
      brewedAt: today
          .subtract(Duration(days: days))
          .add(Duration(hours: 8 + ((i + 1) % 3) * 2, minutes: 15)),
      rating: 9.5 - (i % 5) * 0.5,
      notes: shot
          ? (es ? 'Cereza y chocolate negro' : 'Cherry and dark chocolate')
          : (es ? 'Melocotón y jazmín' : 'Peach and jasmine'),
    );
  }
  await repo.freezeCoffee(
    lotId: (await repo.coffeeLots(ids[2])).single.id,
    grams: 60,
    frozenDate: date(1),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting();
    final manifest = jsonDecode(
      await rootBundle.loadString('FontManifest.json'),
    ) as List<Object?>;
    for (final family in manifest.cast<Map<String, Object?>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font
          in (family['fonts'] as List<Object?>).cast<Map<String, Object?>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  });

  for (final es in [true, false]) {
    final lang = es ? 'es-ES' : 'en-GB';
    testWidgets('render $lang store listing', (tester) async {
      final locale = Locale(es ? 'es' : 'en');
      final device = tester.platformDispatcher;
      device.localeTestValue = Locale(locale.languageCode, es ? 'ES' : 'GB');
      device.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      addTearDown(device.clearLocaleTestValue);
      addTearDown(device.clearAccessibilityFeaturesTestValue);
      final db = memoryDatabase();
      addTearDown(db.close);
      await seed(JournalRepository(db), es);
      tester.view.physicalSize = const Size(390, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final key = GlobalKey();
      Future<void> show(Widget app) async {
        await tester.pumpWidget(RepaintBoundary(key: key, child: app));
        await tester.pumpAndSettle();
      }

      Future<void> capture(int index, String title) async {
        expect(tester.takeException(), isNull);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final page = await boundary.toImage(pixelRatio: 3);
          final frame = await poster(page, index, title);
          await save(frame, 'play/$lang/$index.png');
          page.dispose();
        });
      }

      await show(
        HolyBeansApp(
          services: AppServices(database: db),
          initialLocale: locale,
        ),
      );
      await tapBottomDestination(tester, 2);
      expect(find.text('La Primavera'), findsWidgets);
      await capture(1, es ? 'Repite tu mejor café' : 'Brew that cup again');
      await tapBottomDestination(tester, 1);
      expect(find.text('Kiamabara'), findsWidgets);
      await capture(2, es ? 'Controla cada bolsa' : 'Track every bag');
      await tester.tap(find.byKey(const ValueKey('beans-calendar')));
      await tester.pumpAndSettle();
      await capture(4, es ? 'Café en su punto' : 'Time it just right');
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      await tapBottomDestination(tester, 0);
      await tester.tap(
        find.byTooltip(lookupAppLocalizations(locale).statsTitle),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stats-range-week')));
      await tester.pumpAndSettle();
      await capture(5, es ? 'Tu semana en cifras' : 'Your week in coffee');

      final minutes = TextEditingController(text: '0');
      final seconds = TextEditingController(text: '14');
      final timer = BrewTimer(minutes: minutes, seconds: seconds);
      await show(
        localizedApp(
          locale: locale,
          theme: AppTheme.dark(),
          debugShowCheckedModeBanner: false,
          home: ProfileGuidePage(
            profile: ExtractionProfile.example(
              'demo',
              'Espresso',
            ).copyWith(targetGrams: 38),
            timer: timer,
          ),
        ),
      );
      await capture(3, es ? 'Sigue la extracción' : 'Follow the extraction');
      await tester.pumpWidget(const SizedBox.shrink());
      timer.dispose();
      minutes.dispose();
      seconds.dispose();
      await tester.runAsync(
        () async => save(await banner(es), 'play/$lang/feature.png'),
      );
    });
  }
}

Future<void> save(ui.Image frame, String path) async {
  final data = (await frame.toByteData())!;
  final rgb = img.Image.fromBytes(
    width: frame.width,
    height: frame.height,
    bytes: data.buffer,
    numChannels: 4,
  ).convert(numChannels: 3);
  frame.dispose();
  File(path).writeAsBytesSync(img.encodePng(rgb));
  Directory('artifacts').createSync();
  File('artifacts/${path.replaceAll('/', '-')}').writeAsBytesSync(
    img.encodePng(
      img.copyResize(rgb, width: 360, interpolation: img.Interpolation.average),
    ),
  );
}

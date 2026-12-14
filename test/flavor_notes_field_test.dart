import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/flavor_descriptors.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/flavor_note_chip.dart';
import 'package:holybeans/ui/core/flavor_note_labels.dart';
import 'package:holybeans/ui/core/flavor_note_symbols.dart';
import 'package:holybeans/ui/core/flavor_notes_field.dart';
import 'package:holybeans/ui/core/monochrome_emoji.dart';

import 'helpers/ui_test_support.dart';

Future<void> showEditor(
  WidgetTester tester,
  TextEditingController controller, {
  String language = 'es',
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  await tester.pumpWidget(
    localizedApp(
      locale: Locale(language),
      theme: ThemeData(brightness: brightness),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [FlavorNotesField(controller: controller)],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  final input = find.byKey(const ValueKey('coffee-flavor-profile'));

  test('only whole named notes get a symbol, independent of language', () {
    for (final (note, glyph) in [
      ('Y melocotón', '🍑'),
      ('peach', '🍑'),
      ('durazno', '🍑'),
      ('honey', '🍯'),
      ('miel', '🍯'),
      ('jazmin', '🌼'),
      ('pineapple', '🍍'),
      ('chocolate negro', '🍫'),
      ('dark chocolate', '🍫'),
    ]) {
      expect(flavorNoteSymbol(note), glyph, reason: note);
    }
    for (final note in [
      'tarta de limón',
      'honey and chocolate',
      'floral',
      '+2',
    ]) {
      expect(flavorNoteSymbol(note), isNull, reason: note);
    }
    expect(
      FlavorNoteChip.compactInsets('miel'),
      greaterThan(FlavorNoteChip.compactInsets('floral')),
    );
  });

  testWidgets('monochrome symbols stay inside suggestions and selected notes', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    for (final brightness in Brightness.values) {
      await showEditor(tester, controller, brightness: brightness);
      await tester.enterText(input, 'hon');
      await tester.pumpAndSettle();
      final choice = find.widgetWithText(ActionChip, 'miel');
      expect(
        find.descendant(of: choice, matching: find.text('🍯')),
        findsOneWidget,
      );
      await tester.tap(choice);
      await tester.pumpAndSettle();
      expect(controller.text, 'miel');
      final icon = tester.widget<Text>(
        find.descendant(of: find.byType(InputChip), matching: find.text('🍯')),
      );
      expect(icon.style!.fontFamily, 'NotoEmoji');
      final color = icon.style!.color!;
      expect(color.r, color.g);
      expect(color.g, color.b);
      expect(find.bySemanticsLabel('🍯'), findsNothing);
      await tester.tap(find.byTooltip('Quitar miel'));
      await tester.pumpAndSettle();
      expect(controller.text, isEmpty);
    }
  });

  test('every group has readable text against its tint in both themes', () {
    for (final theme in [AppTheme.light(), AppTheme.dark()]) {
      final colors = theme.colorScheme;
      final accents = <Color>{};
      for (final group in FlavorGroup.values) {
        expect(accents.add(group.accent(colors.brightness)), isTrue);
        final palette = group.colors(colors);
        final ink = palette.ink.computeLuminance() + .05;
        final background = palette.background.computeLuminance() + .05;
        expect(
          ink > background ? ink / background : background / ink,
          greaterThanOrEqualTo(4.5),
          reason: '${colors.brightness} $group',
        );
      }
    }
  });

  testWidgets(
    'normalization covers imports, paste, pending input and removal',
    (tester) async {
      const raw = 'Y Melocotón, TARTA DE LA ABUELA';
      final controller = TextEditingController(text: raw);
      addTearDown(controller.dispose);
      await showEditor(tester, controller);
      expect(find.text('melocotón'), findsOneWidget);
      expect(find.text('tarta de la abuela'), findsOneWidget);
      expect(controller.text, raw);
      await tester.enterText(
        input,
        'Peach, Y FRUTOS ROJOS, And Chocolate y naranja',
      );
      await tester.pumpAndSettle();
      expect(controller.text, '$raw, frutos rojos, chocolate y naranja');
      await tester.tap(find.byTooltip('Quitar melocotón'));
      await tester.pumpAndSettle();
      expect(
        controller.text,
        'TARTA DE LA ABUELA, frutos rojos, chocolate y naranja',
      );
    },
  );

  testWidgets('visible prefixes outrank secondary aliases before truncation', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await showEditor(tester, controller);
    await tester.enterText(input, 'y ca');
    await tester.pumpAndSettle();
    final choices = tester.widgetList<ActionChip>(find.byType(ActionChip));
    expect(choices, hasLength(5));
    for (final choice in choices) {
      expect((choice.label as Text).data, startsWith('ca'));
    }
    final suggestion = find.widgetWithText(ActionChip, 'cacao');
    final background = tester.widget<ActionChip>(suggestion).backgroundColor;
    await tester.tap(suggestion);
    await tester.pumpAndSettle();
    expect(controller.text, 'cacao');
    expect(
      tester.widget<InputChip>(find.byType(InputChip)).backgroundColor,
      background,
    );
  });

  testWidgets('cards fit more labels with space and announce all when narrow', (
    tester,
  ) async {
    Future<void> show(double width) async {
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          theme: AppTheme.light(),
          home: Scaffold(
            body: SizedBox(
              width: width,
              child: const FlavorNotes(
                profile: 'Cocoa, miel, y Lime, Ron',
                compact: true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.bySemanticsLabel('cacao, miel, lima, ron'), findsOneWidget);
    }

    await show(500);
    expect(find.byType(FlavorNoteChip), findsNWidgets(4));
    expect(find.text('ron'), findsOneWidget);
    expect(find.byType(MonochromeEmoji), findsNWidgets(4));
    await show(165);
    expect(find.text('+3'), findsOneWidget);
    expect(find.text('ron'), findsNothing);
    expect(find.byType(MonochromeEmoji), findsOneWidget);
  });

  testWidgets('comma, paste and Enter create chips; pending note is included', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await showEditor(tester, controller);
    await tester.enterText(
      input,
      'Peach, jazmin, melocotón, tarta de la abuela, cacao',
    );
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(3));
    expect(controller.text, 'melocotón, jazmín, tarta de la abuela, cacao');
    expect(tester.widget<TextFormField>(input).controller!.text, ' cacao');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNWidgets(4));
    expect(tester.widget<TextFormField>(input).controller!.text, '');
    await tester.tap(find.byTooltip('Quitar jazmín'));
    await tester.pumpAndSettle();
    expect(controller.text, 'melocotón, tarta de la abuela, cacao');
    await tester.enterText(input, 'Honey');
    await tester.pumpAndSettle();
    expect(controller.text, 'melocotón, tarta de la abuela, cacao, miel');
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(controller.text, 'melocotón, tarta de la abuela, cacao');
  });

  testWidgets(
    'select bilingual suggestion, duplicates excluded and all removable',
    (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await showEditor(tester, controller, language: 'en');
      await tester.enterText(input, 'albar');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'apricot'), findsOneWidget);
      await tester.tap(find.widgetWithText(ActionChip, 'apricot'));
      await tester.pumpAndSettle();
      expect(controller.text, 'apricot');
      await tester.enterText(input, 'albar');
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ActionChip, 'apricot'), findsNothing);
      await tester.enterText(input, '');
      await tester.tap(find.byTooltip('Remove apricot'));
      await tester.pumpAndSettle();
      expect(controller.text, '');
    },
  );

  testWidgets(
    'opening, rebuilding, locale and external updates preserve raw storage',
    (tester) async {
      const raw = ' Peach , JASMINE, lemon cake, durazno ';
      final controller = TextEditingController(text: raw);
      addTearDown(controller.dispose);
      await showEditor(tester, controller);
      expect(
        tester.getCenter(find.text('Notas de cata')).dy,
        lessThan(tester.getTopLeft(find.text('Añadir una nota')).dy),
      );
      expect(controller.text, raw);
      expect(find.widgetWithText(InputChip, 'melocotón'), findsNWidgets(2));
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(controller.text, raw);
      await showEditor(tester, controller, language: 'en');
      expect(controller.text, raw);
      expect(find.widgetWithText(InputChip, 'peach'), findsNWidgets(2));
      controller.text = 'miel, cacao';
      await tester.pumpAndSettle();
      expect(find.widgetWithText(InputChip, 'honey'), findsOneWidget);
      expect(find.widgetWithText(InputChip, 'cocoa'), findsOneWidget);
      expect(controller.text, 'miel, cacao');
      await tester.enterText(input, 'Honey,');
      await tester.pumpAndSettle();
      expect(controller.text, 'miel, cacao');
    },
  );

  testWidgets('replacing parent controller reads the new imported profile', (
    tester,
  ) async {
    final first = TextEditingController(text: 'Peach');
    final second = TextEditingController(text: 'Rose, custom');
    addTearDown(first.dispose);
    addTearDown(second.dispose);
    await showEditor(tester, first);
    await showEditor(tester, second);
    expect(find.widgetWithText(InputChip, 'rosa'), findsOneWidget);
    expect(find.widgetWithText(InputChip, 'melocotón'), findsNothing);
    first.text = 'lemon';
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'rosa'), findsOneWidget);
    expect(second.text, 'Rose, custom');
  });

  for (final language in ['es', 'en']) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'narrow large-text editor and saved chips ($language, $brightness)',
        (tester) async {
          tester.view.physicalSize = const Size(320, 1000);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final controller = TextEditingController(
            text: 'dark chocolate, jasmine, ${'long personal note ' * 8}',
          );
          addTearDown(controller.dispose);
          await showEditor(
            tester,
            controller,
            language: language,
            brightness: brightness,
            textScale: 1.5,
          );
          expect(tester.takeException(), isNull);
          final context = tester.element(input);
          final s = AppLocalizations.of(context);
          for (final descriptor in FlavorDescriptor.values) {
            expect(
              descriptor.aliases.any((alias) => alias == descriptor.label(s)),
              isTrue,
              reason: descriptor.name,
            );
          }
          await tester.enterText(input, 'choc');
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          final chips = tester.widgetList<FlavorNoteChip>(
            find.byType(FlavorNoteChip),
          );
          expect(chips.first.note, 'dark chocolate');
          await tester.pumpWidget(
            localizedApp(
              locale: Locale(language),
              theme: ThemeData(brightness: brightness),
              home: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: FlavorNotes(profile: controller.text, compact: true),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text('+3'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}

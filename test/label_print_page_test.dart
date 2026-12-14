import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/label_output_preferences.dart';
import 'package:holybeans/data/preferences/share_template_settings.dart';
import 'package:holybeans/data/services/label_printer.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/labels/label_editor.dart';
import 'package:holybeans/ui/labels/label_print_page.dart';
import 'package:holybeans/ui/labels/label_renderer.dart';
import 'package:holybeans/ui/labels/label_values.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/fake_label_printer.dart';
import 'helpers/test_database.dart';
import 'helpers/ui_test_support.dart';

const coffee = Coffee(
  id: 'c',
  name: 'Café Sidama',
  roaster: 'Roaster',
  isFavorite: false,
  isDecaf: false,
  createdAtMs: 0,
  updatedAtMs: 0,
);
const lot = CoffeeLot(
  id: 'l',
  coffeeId: 'c',
  roastDate: '2026-10-20',
  createdAtMs: 0,
  updatedAtMs: 0,
);

void main() {
  setUpAll(initializeDateFormatting);
  late AppDatabase db;
  late FakeLabelPrinter printer;
  setUp(() {
    db = memoryDatabase();
    printer = FakeLabelPrinter();
  });
  tearDown(() async {
    printer.dispose();
    await db.close();
  });

  Future<void> mount(
    WidgetTester tester, {
    bool multiple = false,
    List<FrozenPortion> portions = const [],
    FrozenPortion? initialPortion,
    Map<LabelKind, String> defaults = const {},
    String locale = 'en',
    List<FakeLabelPrinter> others = const [],
    List<LabelTemplate> templates = const [],
    LabelOutputPreferences? outputPreferences,
  }) async {
    await tester.pumpWidget(
      localizedApp(
        locale: Locale(locale),
        home: LabelPrintPage(
          coffee: coffee,
          components: const [],
          lots: [
            lot,
            if (multiple)
              const CoffeeLot(
                id: 'l2',
                coffeeId: 'c',
                roastDate: '2026-10-21',
                createdAtMs: 0,
                updatedAtMs: 0,
              ),
          ],
          portions: portions,
          initialPortion: initialPortion,
          defaults: defaults,
          templates: templates,
          settings: ShareTemplateSettings(db),
          printer: printer,
          outputPreferences: outputPreferences,
          otherPrinters: others,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  Future<void> openPanel(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
  }

  test('each label picker covers exactly its supported fields', () async {
    final s = await AppLocalizations.delegate.load(const Locale('es'));
    for (final kind in LabelKind.values) {
      final fields = labelTemplateFields(s, kind, const {});
      final tags = kind == LabelKind.coffee ? coffeeLabelTags : frozenLabelTags;
      expect(fields.names.keys.toSet(), tags);
      expect(fields.groups.values.expand((group) => group).toSet(), tags);
    }
  });

  testWidgets(
    'search inserts at the caret, keeps the preview and allows undo',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await mount(tester, locale: 'es');
      final body = find.byKey(const ValueKey('label-body'));
      await tester.enterText(body, '<roast_date>!');
      final controller = tester.widget<TextField>(body).controller!;
      controller.selection = const TextSelection.collapsed(offset: 12);
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(const ValueKey('label-print')), findsNothing);
      await openPanel(tester, 'template-tags');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('template-tag-search')),
        'dias',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final result = find.byKey(const ValueKey('template-tag-days_from_roast'));
      expect(tester.getBottomLeft(result).dy, lessThanOrEqualTo(544));
      expect(
        find.byKey(const ValueKey('label-expand')).hitTestable(),
        findsOneWidget,
      );
      expect(body.hitTestable(), findsOneWidget);
      await tester.tap(result);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 600));
      expect(controller.text, '<roast_date> <days_from_roast>!');
      await tester.tap(find.byIcon(Icons.undo));
      await tester.pumpAndSettle();
      expect(controller.text, '<roast_date>!');
      expect(printer.jobs, 0);
    },
  );

  testWidgets('coffee autocomplete excludes portion and brew fields', (
    tester,
  ) async {
    await mount(tester);
    final body = find.byKey(const ValueKey('label-body'));
    await tester.enterText(body, '<do');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('complete-dose')), findsNothing);
    await tester.enterText(body, '<por');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('complete-portion_weight')), findsNothing);
    await tester.enterText(body, '<roast_d');
    await tester.pumpAndSettle();
    await openPanel(tester, 'complete-roast_date');
    expect(tester.widget<TextField>(body).controller!.text, '<roast_date>');
  });

  testWidgets(
    'expanded paper shows the same raster and missing field warning',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester, locale: 'es');
      final body = find.byKey(const ValueKey('label-body'));
      final s = AppLocalizations.of(tester.element(body));
      await tester.enterText(body, '<region>');
      await tester.pumpAndSettle();
      final warning = find.text(s.labelMissingFields(s.region));
      expect(
        tester.getBottomLeft(warning).dy,
        lessThan(tester.getTopLeft(body).dy),
      );
      final layout = tester
          .widget<LabelPreview>(find.byType(LabelPreview))
          .layout;
      expect(layout.markdown, '—');
      await openPanel(tester, 'label-expand');
      final enlarged = find.descendant(
        of: find.byType(InteractiveViewer),
        matching: find.byType(LabelPreview),
      );
      expect(tester.widget<LabelPreview>(enlarged).layout, same(layout));
      expect(warning.hitTestable(), findsOneWidget);
      await tester.tap(find.byType(CloseButton));
      await tester.pumpAndSettle();
      expect(body.hitTestable(), findsOneWidget);
    },
  );

  testWidgets('portion shortcut previews the selected bag and frozen default', (
    tester,
  ) async {
    const portion = FrozenPortion(
      id: 'target',
      lotId: 'l2',
      label: 'AZ94T',
      frozenDate: '2026-10-25',
      initialGrams: 45,
      remainingGrams: 30,
      createdAtMs: 0,
      updatedAtMs: 0,
    );
    await mount(
      tester,
      multiple: true,
      portions: [
        portion.copyWith(id: 'other', lotId: 'l', label: 'OTHER'),
        portion,
      ],
      initialPortion: portion,
      templates: const [
        LabelTemplate(
          id: 'frozen',
          name: 'Frozen default',
          kind: LabelKind.frozen,
          body: '<bag_code> <portion_label> <portion_weight>',
        ),
      ],
      defaults: const {LabelKind.frozen: 'frozen'},
    );
    await openPanel(tester, 'label-source-panel');
    final selector = find.byKey(const ValueKey('label-portion'));
    expect(
      tester.widget<DropdownButtonFormField<String>>(selector).initialValue,
      portion.id,
    );
    expect(
      tester.widget<LabelPreview>(find.byType(LabelPreview)).layout.markdown,
      'l2 AZ94T 45 g',
    );
    await tester.enterText(
      find.byKey(const ValueKey('label-body')),
      '<portion_w',
    );
    await tester.pumpAndSettle();
    await openPanel(tester, 'complete-portion_weight');
    expect(
      tester.widget<LabelPreview>(find.byType(LabelPreview)).layout.markdown,
      '45 g',
    );
    expect(printer.jobs, 0);
  });

  testWidgets('PM240 transfer can be stopped while the editor is busy', (
    tester,
  ) async {
    printer.dispose();
    final transfer = _TransferPrinter();
    printer = transfer;
    await printer.connect();
    await mount(tester);
    await reveal(tester, 'label-print');
    await tester.tap(find.byKey(const ValueKey('label-print')));
    for (var i = 0; i < 100 && !printer.printing; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(printer.printing, isTrue);
    final strings = AppLocalizations.of(
      tester.element(find.byType(LabelPrintPage)),
    );
    expect(find.text(strings.labelSendingProgress(25)), findsOneWidget);
    final stop = find.byKey(const ValueKey('label-print-disconnect'));
    expect(stop.hitTestable(), findsOneWidget);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(printer.connected, isFalse);
    expect(printer.printing, isFalse);
    expect(printer.jobs, 1);
    expect(find.text(strings.labelPrintCancelled), findsOneWidget);
    expect(find.text(strings.labelSent), findsNothing);
    expect(stop, findsNothing);
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('label-export')))
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile preview sits immediately above the taller editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(tester);
    await reveal(tester, 'label-preview');
    final preview = tester.getRect(find.byType(LabelPreview));
    final editor = tester.getRect(find.byKey(const ValueKey('label-body')));
    expect(editor.top - preview.bottom, inInclusiveRange(12, 36));
    expect(editor.height, greaterThan(115));
    expect(
      find.byKey(const ValueKey('template-tag-search')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'resizing keeps the draft, selection and focus beside its preview',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await mount(tester);
      await reveal(tester, 'label-body');
      final body = find.byKey(const ValueKey('label-body'));
      await tester.enterText(body, 'My coffee');
      final controller = tester.widget<TextField>(body).controller!;
      controller.selection = const TextSelection.collapsed(offset: 3);
      tester.view.physicalSize = const Size(1100, 844);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byType(LabelEditor));
      await tester.pumpAndSettle();
      final preview = tester.getRect(find.byType(LabelPreview));
      final editor = tester.getRect(body);
      expect(preview.right, lessThan(editor.left));
      expect(
        preview.overlaps(Rect.fromLTRB(0, editor.top, 1100, editor.bottom)),
        isTrue,
      );
      expect(controller.text, 'My coffee');
      expect(controller.selection.baseOffset, 3);
      expect(
        tester
            .widget<EditableText>(
              find.descendant(of: body, matching: find.byType(EditableText)),
            )
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(
        tester.widget<LabelPreview>(find.byType(LabelPreview)).layout.markdown,
        'My coffee',
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'preview and text remain visible when the mobile keyboard opens',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await mount(tester);
      await reveal(tester, 'label-body');
      await tester.enterText(
        find.byKey(const ValueKey('label-body')),
        'My coffee',
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      final preview = tester.getRect(find.byType(LabelPreview));
      final editable = tester.getRect(find.byType(EditableText));
      expect(preview.top, greaterThanOrEqualTo(kToolbarHeight));
      expect(preview.bottom, lessThan(editable.top));
      expect(editable.bottom, lessThanOrEqualTo(544));
      expect(tester.takeException(), isNull);
    },
  );

  for (final model in LabelPrinterModel.values.where(
    (m) => m != LabelPrinterModel.d110,
  )) {
    testWidgets(
      'switching to ${model.label} replaces paper, preview and print target',
      (tester) async {
        final b1 = FakeLabelPrinter(model: model);
        addTearDown(b1.dispose);
        await printer.connect();
        await mount(tester, others: [b1]);
        await openPanel(tester, 'label-setup');
        expect(
          tester
              .widget<DropdownButton<LabelPaper>>(
                find.descendant(
                  of: find.byKey(const ValueKey('label-paper-d110')),
                  matching: find.byType(DropdownButton<LabelPaper>),
                ),
              )
              .items!
              .every((item) => item.value!.model == LabelPrinterModel.d110),
          isTrue,
        );
        await tester.tap(find.byKey(const ValueKey(LabelPrinterModel.d110)));
        await tester.pumpAndSettle();
        await tester.tap(find.text(model.displayName).last);
        await tester.pumpAndSettle();
        expect(printer.connected, isFalse);
        final b1Paper = tester.widget<DropdownButtonFormField<LabelPaper>>(
          find.byKey(ValueKey('label-paper-${model.name}')),
        );
        expect(b1Paper.initialValue, model.defaultPaper);
        expect(
          tester
              .widget<DropdownButton<LabelPaper>>(
                find.descendant(
                  of: find.byKey(ValueKey('label-paper-${model.name}')),
                  matching: find.byType(DropdownButton<LabelPaper>),
                ),
              )
              .items!
              .every((item) => item.value!.model == model),
          isTrue,
        );
        await reveal(tester, 'label-preview');
        expect(
          tester
              .widget<LabelPreview>(find.byKey(const ValueKey('label-preview')))
              .layout
              .paper,
          model.defaultPaper,
        );
        await reveal(tester, 'label-print');
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('label-print')))
              .onPressed,
          isNull,
        );
        expect(b1.jobs, 0);
        b1.completion = Completer<void>();
        await b1.connect();
        await tester.pumpAndSettle();
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('label-print')))
            .onPressed!();
        // Preview and output now share a raster future started during build.
        // Let engine image IO finish and pump its continuations in the test zone.
        for (var n = 0; n < 100 && b1.jobs == 0; n++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump();
        }
        await tester.pump();
        expect(find.text('Printing…'), findsOneWidget);
        expect(
          tester
              .widget<FilledButton>(find.byKey(const ValueKey('label-print')))
              .onPressed,
          isNull,
        );
        b1.completion!.complete();
        await tester.pumpAndSettle();
        expect(b1.jobs, 1);
        expect(b1.lastPaper, model.defaultPaper);
        expect(
          b1.lastPixels!.length,
          model.defaultPaper.printableWidth *
              model.defaultPaper.printableHeight,
        );
        expect(printer.jobs, 0);
        final strings = lookupAppLocalizations(const Locale('en'));
        expect(
          find.text(
            model == LabelPrinterModel.typonosPm240
                ? strings.labelSent
                : strings.labelPrinted,
          ),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets('remembers model and each paper across switching and reopening', (
    tester,
  ) async {
    final preferences = _MemoryOutputPreferences();
    final b1 = FakeLabelPrinter(model: LabelPrinterModel.b1);
    addTearDown(b1.dispose);
    await mount(tester, others: [b1], outputPreferences: preferences);
    await openPanel(tester, 'label-setup');
    Future<void> chooseModel(LabelPrinterModel current, String next) async {
      await tester.tap(find.byKey(ValueKey(current)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Niimbot $next').last);
      await tester.pumpAndSettle();
    }

    await chooseModel(LabelPrinterModel.d110, 'B1');
    await tester.tap(find.byKey(const ValueKey('label-paper-b1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('40 × 40 mm').last);
    await tester.pumpAndSettle();
    await chooseModel(LabelPrinterModel.b1, 'D110');
    expect(preferences.model, LabelPrinterModel.d110);
    await chooseModel(LabelPrinterModel.d110, 'B1');
    expect(preferences.paperFor(LabelPrinterModel.b1), LabelPaper.mm40x40);
    await tester.pumpWidget(const SizedBox.shrink());
    await mount(tester, others: [b1], outputPreferences: preferences);
    await openPanel(tester, 'label-setup');
    expect(find.byKey(const ValueKey(LabelPrinterModel.b1)), findsOneWidget);
    expect(
      tester
          .widget<DropdownButtonFormField<LabelPaper>>(
            find.byKey(const ValueKey('label-paper-b1')),
          )
          .initialValue,
      LabelPaper.mm40x40,
    );
    await reveal(tester, 'label-preview');
    expect(
      tester.widget<LabelPreview>(find.byType(LabelPreview)).layout.paper,
      LabelPaper.mm40x40,
    );
    expect(b1.jobs, 0);
    expect(b1.connected, isFalse);
  });

  for (final locale in ['en', 'es']) {
    for (final model in [
      LabelPrinterModel.marklifeP12,
      LabelPrinterModel.pristarP15,
      LabelPrinterModel.fichero5836,
      LabelPrinterModel.typonosPm240,
    ]) {
      testWidgets(
        '${model.label} selection, paper and explicit printing in $locale',
        (tester) async {
          final selected = FakeLabelPrinter(model: model);
          addTearDown(selected.dispose);
          final preferences = _MemoryOutputPreferences();
          await mount(
            tester,
            others: [selected],
            locale: locale,
            outputPreferences: preferences,
          );
          await openPanel(tester, 'label-setup');
          await tester.tap(find.byKey(const ValueKey(LabelPrinterModel.d110)));
          await tester.pumpAndSettle();
          await tester.tap(find.text(model.displayName).last);
          await tester.pumpAndSettle();
          final strings = lookupAppLocalizations(Locale(locale));
          expect(
            find.text(
              model.continuousTape
                  ? strings.labelContinuousPaperHint
                  : strings.labelPaperHint,
            ),
            findsOneWidget,
          );
          if (model == LabelPrinterModel.typonosPm240) {
            expect(find.text(strings.labelPm240PaperHint), findsOneWidget);
          }
          expect(
            preferences.paperFor(selected.model),
            selected.model.defaultPaper,
          );
          expect(selected.jobs, 0);
          await reveal(tester, 'label-body');
          await tester.enterText(
            find.byKey(const ValueKey('label-body')),
            'Coffee',
          );
          await tester.pumpAndSettle();
          await reveal(tester, 'label-preview');
          final preview = tester.widget<LabelPreview>(
            find.byType(LabelPreview),
          );
          expect(
            preview.layout.paper.printableWidth,
            model == LabelPrinterModel.typonosPm240 ? 384 : 320,
          );
          expect(
            preview.layout.paper.printableHeight,
            model == LabelPrinterModel.typonosPm240 ? 224 : 96,
          );
          await selected.connect();
          await tester.pumpAndSettle();
          await reveal(tester, 'label-print');
          expect(selected.jobs, 0);
          await tester.tap(find.byKey(const ValueKey('label-print')));
          for (var n = 0; n < 100 && selected.jobs == 0; n++) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await tester.pump();
          }
          await tester.pumpAndSettle();
          expect(selected.jobs, 1);
          expect(selected.lastPaper, selected.model.defaultPaper);
          expect(
            selected.lastPixels,
            hasLength(
              model == LabelPrinterModel.typonosPm240 ? 384 * 224 : 320 * 96,
            ),
          );
          expect(printer.jobs, 0);
          expect(
            find.text(
              model == LabelPrinterModel.typonosPm240
                  ? strings.labelSent
                  : strings.labelPrinted,
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  testWidgets('unavailable remembered model falls back to available printer', (
    tester,
  ) async {
    final preferences = _MemoryOutputPreferences();
    await preferences.remember(LabelPaper.mm40x40);
    await mount(tester, outputPreferences: preferences);
    await openPanel(tester, 'label-setup');
    expect(find.byKey(const ValueKey(LabelPrinterModel.d110)), findsOneWidget);
    expect(
      tester
          .widget<DropdownButtonFormField<LabelPaper>>(
            find.byKey(const ValueKey('label-paper-d110')),
          )
          .initialValue,
      LabelPaper.mm15x30,
    );
  });

  for (final (region, roast, frozen) in [
    (const Locale('en', 'GB'), '20/10/2026', '25/10/2026'),
    (const Locale('en', 'US'), '10/20/2026', '10/25/2026'),
  ]) {
    testWidgets('label source dates follow $region without printing', (
      tester,
    ) async {
      tester.platformDispatcher.localeTestValue = region;
      addTearDown(tester.platformDispatcher.clearLocaleTestValue);
      await mount(
        tester,
        multiple: true,
        locale: 'es',
        portions: const [
          FrozenPortion(
            id: 'f',
            lotId: 'l',
            label: 'F123',
            frozenDate: '2026-10-25',
            initialGrams: 18,
            remainingGrams: 18,
            createdAtMs: 0,
            updatedAtMs: 0,
          ),
        ],
      );
      final lots = find.byKey(const ValueKey('label-lot-coffee'));
      await Scrollable.ensureVisible(tester.element(lots), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(lots);
      await tester.pumpAndSettle();
      expect(find.text('Bolsa · l · $roast'), findsWidgets);
      expect(find.textContaining('2026-10-20'), findsNothing);
      await tester.tap(find.text('Bolsa · l · $roast').last);
      await tester.pumpAndSettle();
      final kind = find.byType(DropdownButtonFormField<LabelKind>);
      await Scrollable.ensureVisible(tester.element(kind), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(kind);
      await tester.pumpAndSettle();
      final s = lookupAppLocalizations(const Locale('es'));
      await tester.tap(find.text(s.labelFrozen).last);
      await tester.pumpAndSettle();
      final portions = find.byKey(const ValueKey('label-portion'));
      await Scrollable.ensureVisible(tester.element(portions), alignment: 0.5);
      await tester.pumpAndSettle();
      await tester.tap(portions);
      await tester.pumpAndSettle();
      expect(find.text('F123 · $frozen'), findsWidgets);
      expect(find.textContaining('2026-10-25'), findsNothing);
      expect(printer.jobs, 0);
    });
  }

  testWidgets('requires a lot when ambiguous and a connected printer', (
    tester,
  ) async {
    await mount(tester, multiple: true);
    await reveal(tester, 'label-export');
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('label-export')))
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('label-print')))
          .onPressed,
      isNull,
    );
    expect(printer.jobs, 0);
  });

  testWidgets('unknown fields and overflowing labels disable export', (
    tester,
  ) async {
    await mount(tester);
    await reveal(tester, 'label-body');
    await tester.enterText(find.byKey(const ValueKey('label-body')), '<dose>');
    await tester.pumpAndSettle();
    expect(find.textContaining('dose'), findsWidgets);
    await reveal(tester, 'label-export');
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('label-export')))
          .onPressed,
      isNull,
    );
    await reveal(tester, 'label-body');
    await tester.enterText(
      find.byKey(const ValueKey('label-body')),
      List.filled(20, 'coffee').join('\n'),
    );
    await tester.pumpAndSettle();
    await reveal(tester, 'label-export');
    expect(
      tester
          .widget<OutlinedButton>(find.byKey(const ValueKey('label-export')))
          .onPressed,
      isNull,
    );
    expect(printer.jobs, 0);
  });

  testWidgets('saving a custom template persists content without printing', (
    tester,
  ) async {
    await mount(tester);
    await reveal(tester, 'label-body');
    await tester.enterText(
      find.byKey(const ValueKey('label-body')),
      '**<coffee>**\n<roast_date>',
    );
    await reveal(tester, 'label-template-save');
    await tester.tap(find.byKey(const ValueKey('label-template-save')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('label-template-name')),
      'My bag',
    );
    await tester.pump();
    await tester.tap(find.text('Save').last);
    await tester.pumpAndSettle();
    final saved = (await ShareTemplateSettings(
      db,
    ).load()).labelTemplates.single;
    expect(saved.name, 'My bag');
    expect(saved.body, '**<coffee>**\n<roast_date>');
    expect(printer.jobs, 0);
  });

  testWidgets('Spanish page scrolls at large text on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final pro = FakeLabelPrinter(model: LabelPrinterModel.b2Pro);
    addTearDown(pro.dispose);
    await mount(tester, locale: 'es', others: [pro]);
    await openPanel(tester, 'label-setup');
    await tester.tap(find.byKey(const ValueKey(LabelPrinterModel.d110)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Niimbot B2 Pro').last);
    await tester.pumpAndSettle();
    await reveal(tester, 'label-export');
    expect(tester.takeException(), isNull);
  });
}

class _TransferPrinter extends FakeLabelPrinter
    implements LabelTransferProgress {
  _TransferPrinter() : super(model: LabelPrinterModel.typonosPm240) {
    this.completion = Completer<void>();
  }
  @override
  double get transferProgress => 0.25;
  @override
  Future<void> disconnect() async {
    await super.disconnect();
    this.completion!.completeError(StateError('Transfer stopped'));
  }
}

class _MemoryOutputPreferences extends LabelOutputPreferences {
  _MemoryOutputPreferences() : super(File('unused'));
  final papers = <LabelPrinterModel, LabelPaper>{};
  @override
  LabelPaper paperFor(LabelPrinterModel model) =>
      papers[model] ?? model.defaultPaper;
  @override
  Future<void> remember(LabelPaper paper) async {
    model = paper.model;
    papers[paper.model] = paper;
  }
}

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/label_output_preferences.dart';
import 'package:holybeans/data/preferences/share_template_settings.dart';
import 'package:holybeans/data/services/label_printer.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/labels/label_print_page.dart';
import 'package:holybeans/ui/labels/label_renderer.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/fake_label_printer.dart';
import 'helpers/label_page_fixture.dart';

void main() {
  setUpAll(initializeDateFormatting);
  late LabelPageFixture fixture;
  setUp(() => fixture = LabelPageFixture());
  tearDown(() => fixture.dispose());

  testWidgets('copies can be set next to Print before connecting', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(384, 854);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await fixture.mount(tester, locale: 'es');
    final copies = find.byKey(const ValueKey('label-copies'));
    final print = find.byKey(const ValueKey('label-print'));
    expect(copies.hitTestable(), findsOneWidget);
    expect(find.text('Copias'), findsOneWidget);
    expect(tester.getCenter(copies).dy, tester.getCenter(print).dy);
    expect(tester.getRect(copies).right, lessThan(tester.getRect(print).left));
    expect(tester.widget<DropdownButtonFormField<int>>(copies).initialValue, 1);
    await tester.tap(copies);
    await tester.pumpAndSettle();
    await tester.tap(find.text('10').last);
    await tester.pumpAndSettle();
    await openPanel(tester, 'label-connection');
    expect(copies.hitTestable(), findsOneWidget);
    await openPanel(tester, 'label-connection');
    expect(find.text('10'), findsOneWidget);
    final label = find.text('Imprimir');
    expect(
      tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
      isFalse,
    );
    expect(fixture.printer.jobs, 0);
    await fixture.printer.connect();
    await tester.pumpAndSettle();
    await tester.tap(print);
    for (var i = 0; i < 100 && fixture.printer.jobs == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(fixture.printer.jobs, 1);
    expect(fixture.printer.lastCopies, 10);
  });

  testWidgets('PM240 transfer can be stopped while the editor is busy', (
    tester,
  ) async {
    fixture.printer.dispose();
    final transfer = _TransferPrinter();
    fixture.printer = transfer;
    await fixture.printer.connect();
    await fixture.mount(tester);
    await reveal(tester, 'label-print');
    await tester.tap(find.byKey(const ValueKey('label-print')));
    for (var i = 0; i < 100 && !fixture.printer.printing; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    expect(fixture.printer.printing, isTrue);
    final strings = AppLocalizations.of(
      tester.element(find.byType(LabelPrintPage)),
    );
    expect(find.text(strings.labelSendingProgress(25)), findsOneWidget);
    final stop = find.byKey(const ValueKey('label-print-disconnect'));
    expect(stop.hitTestable(), findsOneWidget);
    await tester.tap(stop);
    await tester.pumpAndSettle();
    expect(fixture.printer.connected, isFalse);
    expect(fixture.printer.printing, isFalse);
    expect(fixture.printer.jobs, 1);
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

  for (final model in LabelPrinterModel.values.where(
    (m) => m != LabelPrinterModel.d110,
  )) {
    testWidgets(
      'switching to ${model.label} replaces paper, preview and print target',
      (tester) async {
        final b1 = FakeLabelPrinter(model: model);
        addTearDown(b1.dispose);
        await fixture.printer.connect();
        await fixture.mount(tester, others: [b1]);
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
        expect(fixture.printer.connected, isFalse);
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
        expect(fixture.printer.jobs, 0);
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
    await fixture.mount(tester, others: [b1], outputPreferences: preferences);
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
    await fixture.mount(tester, others: [b1], outputPreferences: preferences);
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
          await fixture.mount(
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
          expect(fixture.printer.jobs, 0);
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
    await fixture.mount(tester, outputPreferences: preferences);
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
      await fixture.mount(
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
      expect(fixture.printer.jobs, 0);
    });
  }

  testWidgets('requires a lot when ambiguous and a connected printer', (
    tester,
  ) async {
    await fixture.mount(tester, multiple: true);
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
    expect(fixture.printer.jobs, 0);
  });

  testWidgets('unknown fields and overflowing labels disable export', (
    tester,
  ) async {
    await fixture.mount(tester);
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
    expect(fixture.printer.jobs, 0);
  });

  testWidgets('saving a custom template persists content without printing', (
    tester,
  ) async {
    await fixture.mount(tester);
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
      fixture.db,
    ).load()).labelTemplates.single;
    expect(saved.name, 'My bag');
    expect(saved.body, '**<coffee>**\n<roast_date>');
    expect(fixture.printer.jobs, 0);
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
    await fixture.mount(tester, locale: 'es', others: [pro]);
    await openPanel(tester, 'label-setup');
    await tester.tap(find.byKey(const ValueKey(LabelPrinterModel.d110)));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Niimbot B2 Pro').last);
    await tester.pumpAndSettle();
    await reveal(tester, 'label-export');
    expect(
      find.byKey(const ValueKey('label-copies')).hitTestable(),
      findsOneWidget,
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('label-print'))).width,
      greaterThanOrEqualTo(48),
    );
    expect(find.byTooltip('Imprimir'), findsOneWidget);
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

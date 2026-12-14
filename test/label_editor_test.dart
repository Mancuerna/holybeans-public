import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/labels/label_editor.dart';
import 'package:holybeans/ui/labels/label_renderer.dart';
import 'package:holybeans/ui/labels/label_values.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/label_page_fixture.dart';

void main() {
  setUpAll(initializeDateFormatting);
  late LabelPageFixture fixture;
  setUp(() => fixture = LabelPageFixture());
  tearDown(() => fixture.dispose());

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
      await fixture.mount(tester, locale: 'es');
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
      expect(fixture.printer.jobs, 0);
    },
  );

  testWidgets('coffee autocomplete excludes portion and brew fields', (
    tester,
  ) async {
    await fixture.mount(tester);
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
      await fixture.mount(tester, locale: 'es');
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
    await fixture.mount(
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
    expect(fixture.printer.jobs, 0);
  });

  testWidgets('mobile preview sits immediately above the taller editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await fixture.mount(tester);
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
      await fixture.mount(tester);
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
      await fixture.mount(tester);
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
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/ui/brews/share_template_editor.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/templates/template_text_controller.dart';

import 'helpers/ui_test_support.dart';

void main() {
  test(
    'insertion separates words and preserves punctuation and selections',
    () {
      final body = TemplateTextController(
        'Espresso.',
        allowedTags: shareTemplateTags.keys.toSet(),
      );
      addTearDown(body.dispose);
      body.insertTag('notes');
      expect(body.text, 'Espresso. <notes>');
      body.selection = const TextSelection(baseOffset: 10, extentOffset: 17);
      body.insertTag('country');
      expect(body.text, 'Espresso. <country>');
      body.text = 'x' * 8000;
      expect(body.insertTag('time'), isFalse);
      expect(body.format('**'), isFalse);
      expect(body.text, 'x' * 8000);
    },
  );

  test(
    'formatting keeps whitespace outside markers and preserves blank lines',
    () {
      final body = TemplateTextController(
        ' a \n\n<time> ',
        allowedTags: shareTemplateTags.keys.toSet(),
      );
      addTearDown(body.dispose);
      body.selection = TextSelection(
        baseOffset: 0,
        extentOffset: body.text.length,
      );
      body.format('~~');
      expect(body.text, ' ~~a~~ \n\n~~<time>~~ ');
      body.selection = TextSelection.collapsed(offset: body.text.length);
      body.format('**');
      expect(body.selection.start, body.text.length - 2);
    },
  );

  testWidgets(
    'autocomplete, formatting, undo and expanded preview follow the selection',
    (tester) async {
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('en'),
          home: ShareTemplateEditor(
            style: ShareTemplateStyle.espresso,
            values: const {'time': '0:28'},
            onSave: (_) async {},
          ),
        ),
      );
      final field = find.byKey(const ValueKey('template-body'));
      final body = tester.widget<TextField>(field).controller!;
      await tester.enterText(field, 'Shot <ti');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('complete-time')));
      await tester.pumpAndSettle();
      expect(body.text, 'Shot <time>');
      body.selection = const TextSelection(baseOffset: 5, extentOffset: 11);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip('Format'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bold'));
      await tester.pumpAndSettle();
      expect(body.text, 'Shot **<time>**');
      await tester.tap(find.byTooltip('Expand preview'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SelectableText>(
              find.descendant(
                of: find.byType(AlertDialog),
                matching: find.byType(SelectableText),
              ),
            )
            .textSpan!
            .toPlainText(),
        'Shot 0:28',
      );
      await tester.tap(find.text('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(body.text, 'Shot <time>');
    },
  );

  testWidgets(
    'categories, localized search and long values work with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        localizedApp(
          locale: const Locale('es'),
          theme: AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          ),
          home: ShareTemplateEditor(
            style: ShareTemplateStyle.filter,
            values: {'coffee': 'Café ' * 80, 'country': 'Colombia'},
            onSave: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, 'Café'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Café'))
            .selected,
        isTrue,
      );
      await tester.drag(
        find.byKey(const ValueKey('template-tag-coffee')),
        const Offset(0, -95),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('template-tag-roaster')),
        findsOneWidget,
      );
      final search = find.byKey(const ValueKey('template-tag-search'));
      await tester.enterText(search, 'pais');
      tester.view.viewInsets = const FakeViewPadding(bottom: 290);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('template-tag-country')),
        findsOneWidget,
      );
      await tester.enterText(search, '<water_profile>');
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('template-tag-water_profile')),
        findsOneWidget,
      );
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}

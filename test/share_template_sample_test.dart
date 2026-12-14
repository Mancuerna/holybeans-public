import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/share_template_editor.dart';
import 'package:holybeans/ui/brews/share_template_values.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'helpers/ui_test_support.dart';

void main() {
  setUpAll(initializeDateFormatting);

  // Fields a brew of the other style does not record.
  const filterOnly = {
    'water',
    'bloom_count',
    'bloom',
    'pour_count',
    'pour_details',
  };
  const espressoOnly = {'preinfusion', 'first_drip', 'pressure', 'profile'};

  for (final locale in ['es', 'en']) {
    test(
      'the $locale espresso warning distinguishes water from its profile',
      () {
        final s = lookupAppLocalizations(Locale(locale));
        final values = sampleShareTemplateValues(
          s,
          ShareTemplateStyle.espresso,
        );
        final missing = TemplateEngine.missingTags('<water>', values);
        expect(missing, {'water'});
        expect(missingTemplateMessage(s, missing), contains('<water_profile>'));
        expect(
          missingTemplateMessage(s, {'tds'}),
          isNot(contains('<water_profile>')),
        );
        expect(
          TemplateEngine.render('<water_profile>', values),
          s.shareTemplateSampleWater,
        );
      },
    );
    for (final style in ShareTemplateStyle.values) {
      test('the $locale ${style.name} sample fills every tag of its style', () {
        final values = sampleShareTemplateValues(
          lookupAppLocalizations(Locale(locale)),
          style,
        );
        final skipped = style == ShareTemplateStyle.espresso
            ? filterOnly
            : espressoOnly;
        for (final tag in shareTemplateTags.keys) {
          expect(
            values[tag]?.trim().isNotEmpty,
            !skipped.contains(tag),
            reason: tag,
          );
        }
      });
    }
  }

  testWidgets('the preview sits under the text and follows it', (tester) async {
    tester.view.physicalSize = const Size(384, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('en'),
        home: Scaffold(
          body: ShareTemplateEditor(
            style: ShareTemplateStyle.filter,
            onSave: (_) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final body = find.byKey(const ValueKey('template-body'));
    final card = find.byKey(const ValueKey('template-preview-card'));
    final help = find.textContaining('Tap a tag to insert it');
    expect(tester.getRect(card).top, greaterThan(tester.getRect(body).bottom));
    expect(help, findsNothing);
    await tester.tap(find.byIcon(Icons.help_outline));
    await tester.pumpAndSettle();
    expect(help, findsOneWidget);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.enterText(body, '<method> · <pour_details> · <preinfusion>');
    await tester.pump();
    final preview = tester
        .widget<SelectableText>(find.byKey(const ValueKey('template-preview')))
        .data!;
    expect(preview, startsWith('V60 · Bloom 1 · 50 g'));
    expect(preview, endsWith(' · —'));
    expect(
      find.textContaining('The sample has no <preinfusion>'),
      findsOneWidget,
    );
  });
}

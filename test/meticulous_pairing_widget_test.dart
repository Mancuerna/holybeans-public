import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/meticulous_client.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/equipment/meticulous_pairing.dart';

import 'helpers/ui_test_support.dart';

void main() {
  for (final language in ['es', 'en']) {
    testWidgets(
      'pairing requires consent, allows retry and can be cancelled in $language',
      (tester) async {
        final locale = Locale(language);
        final s = lookupAppLocalizations(locale);
        var requests = 0;
        bool? result;
        var approval = Completer<void>();
        await tester.pumpWidget(
          localizedApp(
            locale: locale,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    result = await meticulousPairingPrompt(context)(
                      Uri.parse('http://meticulous.local'),
                      () async {
                        requests++;
                        await approval.future;
                      },
                    );
                  },
                  child: Text(s.testConnection),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text(s.testConnection));
        await tester.pumpAndSettle();
        expect(find.text(s.meticulousPairHttp), findsOneWidget);
        expect(find.text('http://meticulous.local'), findsOneWidget);
        expect(requests, 0);
        await tester.tap(find.text(s.meticulousPairRequest));
        await tester.pump();
        expect(find.text(s.meticulousPairWaiting), findsOneWidget);
        expect(requests, 1);
        approval.completeError(PairingFailure.denied);
        await tester.pumpAndSettle();
        expect(find.text(s.meticulousPairDenied), findsOneWidget);
        approval = Completer<void>();
        await tester.tap(find.text(s.retry));
        await tester.pump();
        approval.complete();
        await tester.pumpAndSettle();
        expect(result, isTrue);
        expect(requests, 2);
        expect(find.byType(AlertDialog), findsNothing);

        approval = Completer<void>();
        await tester.tap(find.text(s.testConnection));
        await tester.pumpAndSettle();
        await tester.tap(find.text(s.meticulousPairRequest));
        await tester.pump();
        await tester.tap(find.text(s.cancel));
        await tester.pumpAndSettle();
        expect(result, isFalse);
        approval.complete();
        await tester.pumpAndSettle();
        expect(find.text(s.testConnection), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

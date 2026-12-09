import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/roaster_product.dart';
import 'package:holybeans/ui/beans/roaster_link_dialog.dart';

import 'helpers/ui_test_support.dart';

void main() {
  testWidgets('validates the URL and returns only the chosen bag for review', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(nanoChannel, (call) async {
      expect(call.method, 'status');
      return 'unavailable';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(nanoChannel, null));
    RoasterSelection? result;
    var requests = 0;
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('es'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                result = await showDialog<RoasterSelection>(
                  context: context,
                  builder: (_) => RoasterLinkDialog(
                    read: (url, {required spanish}) async {
                      expect(spanish, isTrue);
                      requests++;
                      return const RoasterProduct(
                        SharedBean(name: 'Kii AB', roaster: 'Nomad'),
                        [
                          (grams: 250.0, price: 23.0, currency: 'EUR'),
                          (grams: 1000.0, price: 92.0, currency: 'EUR'),
                        ],
                        null,
                      );
                    },
                  ),
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.enterText(find.byType(TextField), 'kii-ab');
    await tester.tap(find.text('Leer ficha'));
    await tester.pumpAndSettle();
    expect(requests, 0);
    expect(find.textContaining('HTTPS'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField),
      'https://nomadcoffee.es/products/kii-ab',
    );
    await tester.tap(find.byTooltip('Cómo funciona la importación por enlace'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Este paso funciona sin IA'), findsOneWidget);
    expect(find.textContaining('Si tu móvil es compatible'), findsOneWidget);
    expect(find.textContaining('Dispositivos compatibles'), findsOneWidget);
    expect(requests, 0);
    await tester.tap(find.text('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.text('https://nomadcoffee.es/products/kii-ab'), findsOneWidget);
    await tester.tap(find.text('Leer ficha'));
    await tester.pumpAndSettle();
    expect(requests, 1);
    expect(result, isNull);
    await tester.tap(find.byType(ListTile).last);
    await tester.pumpAndSettle();
    final selected = result!;
    expect(selected.product.forBag(selected.bag).bagGrams, 1000);
    expect(selected.product.forBag(selected.bag).priceCents, 9200);
  });
  testWidgets('offers the download after refreshing an ongoing download', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var status = 'downloading';
    messenger.setMockMethodCallHandler(nanoChannel, (call) async => status);
    addTearDown(() => messenger.setMockMethodCallHandler(nanoChannel, null));
    await tester.pumpWidget(
      localizedApp(locale: const Locale('en'), home: const RoasterLinkDialog()),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNothing);
    expect(find.textContaining('downloading on this device'), findsOneWidget);
    status = 'downloadable';
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('Download Gemini Nano and fill empty fields'),
      findsOneWidget,
    );
    expect(
      tester.widget<CheckboxListTile>(find.byType(CheckboxListTile)).value,
      isFalse,
    );
  });

  testWidgets('reviews local evidence and imports only selected fields', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      nanoChannel,
      (call) async => switch (call.method) {
        'status' => 'available',
        'generate' => '{"producer":{"value":"Ana","quote":"Producer Ana"},"farm":{"value":"Sol","quote":"Farm Sol"}}',
        _ => throw StateError(call.method),
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(nanoChannel, null));
    RoasterSelection? result;
    await tester.pumpWidget(
      localizedApp(
        locale: const Locale('en'),
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showDialog<RoasterSelection>(
                context: context,
                builder: (_) => RoasterLinkDialog(
                  read: (_, {required spanish}) async => const RoasterProduct(
                    SharedBean(name: 'Test', roaster: 'Test'),
                    [],
                    null,
                    description: 'Producer Ana. Farm Sol.',
                  ),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      'https://example.com/coffee',
    );
    await tester.tap(find.byType(CheckboxListTile));
    await tester.tap(find.byType(FilledButton));
    // The underlying reader still shows its progress indicator during review.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(result, isNull);
    await tester.tap(find.text('Farm Sol'));
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(result!.product.bean.origins.single.toJson(), {'producer': 'Ana'});
  });
}

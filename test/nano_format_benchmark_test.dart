import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/data/services/nano_import.dart';

import '../benchmark/nano/comparison.dart';
import '../benchmark/nano/lab.dart';
import '../benchmark/nano/prepare.dart';

class _Bundle extends CachingAssetBundle {
  _Bundle(this.bytes);
  final Uint8List bytes;
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(bytes);
}

void main() {
  test(
    'text and HTML keep the same blocks within the measured context',
    () async {
      final blocks = pairedBlocks(
        '<main><h1>Test</h1><table><tr><th>Farm</th><td>Sol</td></tr></table><nav>ignore</nav><script>ignore</script></main>',
        'Intro',
      );
      expect(blocks.last['text'], 'Farm Sol');
      expect(blocks.last['html'], contains('<th>Farm</th>'));
      final inputs = await fitInputs(
        {
          'missing': ['farm'],
          'description': 'Intro',
          'blocks': blocks,
        },
        650,
        (prompt) async => prompt.contains('Sol') ? 150 : 100,
      );
      expect(inputs['text']!.content, 'Intro\nTest');
      expect(inputs['html']!.evidence, inputs['text']!.content);
      expect(inputs['html']!.content, '<p>Intro</p>\n<h1>Test</h1> ');
    },
  );

  testWidgets(
    'resumes across restarts and exports raw answers, rejected values, scores and durations',
    (tester) async {
      final temp = Directory.systemTemp.createTempSync('nano-lab-test');
      addTearDown(() => temp.deleteSync(recursive: true));
      final pages = List.generate(
        3,
        (i) => <String, Object?>{
          'url': 'https://example.com/$i',
          'reference': {'farm': 'Sol'},
          'missing': ['farm'],
          'description': 'Farm Sol',
          'blocks': [
            {'html': '<p>Farm Sol</p>', 'text': 'Farm Sol'},
          ],
          'baseline': {'name': 'Test'},
          if (i > 0) 'skip': 'test fixture',
        },
      );
      final bundle = _Bundle(
        Uint8List.fromList(
          gzip.encode(
            utf8.encode(jsonEncode({'captureSha256': 'test', 'pages': pages})),
          ),
        ),
      );
      final messenger = tester.binding.defaultBinaryMessenger;
      var calls = 0;
      var quota = true;
      const raw =
          '{"farm":{"value":"Sol","quote":"Farm Sol"},"price":{"value":"20","quote":"20"}}';
      messenger.setMockMethodCallHandler(nanoChannel, (call) async {
        switch (call.method) {
          case 'status':
            return 'available';
          case 'benchmarkDevice':
            return {'model': 'test', 'tokenLimit': 4096};
          case 'benchmarkTokens':
            return 20;
          case 'benchmarkGenerate':
            calls++;
            if (calls == 2 && quota) {
              throw PlatformException(
                code: 'nano_9',
                message: 'busy',
                details: {'retryMs': 1000},
              );
            }
            return [
              {'text': raw, 'finishReason': 1},
            ];
          default:
            throw StateError(call.method);
        }
      });
      const deviceChannel = MethodChannel('holybeans/device');
      messenger.setMockMethodCallHandler(deviceChannel, (call) async => null);
      late Archive report;
      const save = MethodChannel('holybeans/ble-diagnostics');
      messenger.setMockMethodCallHandler(save, (call) async {
        report = ZipDecoder().decodeBytes(call.arguments['bytes'] as Uint8List);
        return true;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(nanoChannel, null);
        messenger.setMockMethodCallHandler(save, null);
        messenger.setMockMethodCallHandler(deviceChannel, null);
      });
      Future<void> waitForText(String text) async {
        final deadline = DateTime.now().add(const Duration(seconds: 30));
        while (find.textContaining(text).evaluate().isEmpty) {
          if (DateTime.now().isAfter(deadline) ||
              find.textContaining('Error: ').evaluate().isNotEmpty) {
            fail(
              'Did not see $text: ${tester.widgetList<Text>(find.byType(Text)).map((w) => w.data).join(' / ')}',
            );
          }
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }

      Future<void> launch(int generation) async {
        await tester.pumpWidget(
          MaterialApp(
            home: DefaultAssetBundle(
              bundle: bundle,
              child: NanoLab(
                key: ValueKey(generation),
                directory: () async => temp,
              ),
            ),
          ),
        );
        await waitForText('Lista para empezar');
      }

      await launch(1);
      await tester.tap(find.textContaining('Iniciar ('));
      await waitForText('En pausa ·');
      expect(calls, 2);
      quota = false;
      await launch(2);
      expect(find.text('1 de 9 combinaciones guardadas'), findsOneWidget);
      await tester.tap(find.text('Continuar prueba'));
      await waitForText('Prueba terminada. Puedes exportar');
      expect(calls, 4);
      await tester.pumpAndSettle();
      final export = find.widgetWithText(OutlinedButton, 'Guardar informe ZIP');
      await tester.ensureVisible(export);
      expect(tester.widget<OutlinedButton>(export).onPressed, isNotNull);
      await tester.tap(export);
      await waitForText('Informe exportado');
      String contents(String name) =>
          utf8.decode(report.findFile(name)!.content);
      final rows = const LineSplitter()
          .convert(contents('results.jsonl'))
          .map((l) => jsonDecode(l) as Json)
          .toList();
      expect(rows.length, 9);
      final generated = rows.where((r) => r['state'] == 'generated');
      expect(generated.length, 3);
      for (final r in generated) {
        expect(r['raw'], raw);
        expect(r['scores'], {'farm': 'match'});
        expect(r['rejected']['price']['reason'], 'not_requested');
        expect(r['inferenceUs'], isA<int>());
      }
      expect(contents('attempts.jsonl'), contains('nano_9'));
      expect(contents('revision.csv'), contains('not_requested'));
      expect(contents('comparativa.csv'), contains('description,3,1,2'));
    },
  );
}

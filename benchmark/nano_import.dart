// Foreground Android benchmark. Put manifest.json and numbered HTML captures
// under the prototype app's files/nano directory. Each manifest entry has a
// url and optionally file and resolvedUrl. Missing files count as failed pages.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    MaterialApp(
      home: Scaffold(
        body: Center(
          child: FutureBuilder(
            future: replay(),
            builder: (context, result) =>
                Text(result.error?.toString() ?? result.data ?? 'Running…'),
          ),
        ),
      ),
    ),
  );
}

Future<String> replay() async {
  final dir = Directory(
    '${(await getApplicationSupportDirectory()).path}/nano',
  );
  final manifest = jsonDecode(
    await File('${dir.path}/manifest.json').readAsString(),
  ) as List;
  // Preserve SDK failures as a distinct benchmark outcome.
  String status;
  try {
    status = await nanoChannel.invokeMethod<String>('status') ?? 'unknown';
  } catch (error) {
    status = 'status error: $error';
  }
  final output = File('${dir.path}/results.jsonl').openWrite();
  try {
    for (final item in manifest.cast<Map<String, dynamic>>()) {
      final row = <String, Object?>{'url': item['url'], 'status': status};
      try {
        final file = item['file'] as String?;
        if (file == null) throw const FormatException('Capture unavailable');
        final source = await File('${dir.path}/$file').readAsString();
        final clock = Stopwatch()..start();
        final product = parseRoasterProduct(
          source,
          Uri.parse((item['resolvedUrl'] ?? item['url']) as String),
          spanish: true,
        );
        row['parseUs'] = clock.elapsedMicroseconds;
        row['baseline'] = product.bean.toJson();
        row['bags'] = [
          for (final b in product.offers) [b.grams, b.price, b.currency],
        ];
        final prompt = nanoPrompt(product);
        row['eligible'] = prompt != null;
        if (prompt != null && status == 'available') {
          clock.reset();
          try {
            final text = await nanoChannel.invokeMethod<String>(
              'generate',
              prompt,
            );
            clock.stop();
            final facts = nanoFacts(product, text ?? '');
            row['facts'] = {
              for (final e in facts.entries)
                e.key: {'value': e.value.value, 'quote': e.value.quote},
            };
            row['enriched'] = applyNanoFacts(product, facts).bean.toJson();
          } finally {
            row['nanoUs'] = clock.elapsedMicroseconds;
          }
        }
      } catch (error) {
        row['error'] = error.toString();
      }
      output.writeln(jsonEncode(row));
      await output.flush();
    }
  } finally {
    await output.close();
  }
  return '${manifest.length} pages · $status';
}

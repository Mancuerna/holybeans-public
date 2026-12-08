import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:holybeans/data/services/device_feedback.dart';
import 'package:holybeans/data/services/nano_import.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:path_provider/path_provider.dart';

import 'comparison.dart';

void main() => runApp(const MaterialApp(home: NanoLab()));

class NanoLab extends StatefulWidget {
  const NanoLab({super.key, this.directory = getApplicationSupportDirectory});
  final Future<Directory> Function() directory;
  @override
  State<NanoLab> createState() => _NanoLabState();
}

class _NanoLabState extends State<NanoLab> with WidgetsBindingObserver {
  List<Json> pages = [];
  final rows = <String, Json>{};
  late Directory dir;
  String corpus = '';
  String fingerprint = '';
  String message = 'Cargando las fichas…';
  bool busy = true;
  bool pause = false;
  bool running = false;
  bool hasAttempts = false;
  Json device = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  int get total => pages.length * formats.length;

  bool initialized = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initialized) {
      initialized = true;
      _action(_load);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    pause = true;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (running && state != AppLifecycleState.resumed) pause = true;
  }

  void _update(String text) {
    if (mounted) setState(() => message = text);
  }

  Future<void> _action(Future<void> Function() task) async {
    if (mounted) setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      _update('Error: $e');
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _load() async {
    final data = await DefaultAssetBundle.of(context)
        .load('nano-format-corpus.bin');
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final bundle = jsonDecode(utf8.decode(gzip.decode(bytes))) as Json;
    corpus = bundle['captureSha256'] as String;
    fingerprint = sha256.convert(bytes).toString();
    pages = (bundle['pages'] as List).cast<Json>();
    if (pages.isEmpty) throw StateError('Corpus incompleto');
    dir = Directory(
      '${(await widget.directory()).path}/format-v1-$fingerprint',
    );
    await dir.create(recursive: true);
    await for (final f in dir.list()) {
      if (f.path.endsWith('.attempt')) hasAttempts = true;
      if (f is File && f.path.endsWith('.result')) {
        final row = jsonDecode(await f.readAsString()) as Json;
        rows[row['id'] as String] = row;
      }
    }
    _update(
      rows.length == pages.length * 3
          ? 'Prueba terminada.'
          : 'Lista para empezar o continuar.',
    );
  }

  Future<void> _save(String name, Json value) async {
    final f = File('${dir.path}/$name.tmp');
    await f.writeAsString(jsonEncode(value), flush: true);
    await f.rename('${dir.path}/$name');
  }

  Future<void> _run() async {
    pause = false;
    var status = await nanoChannel.invokeMethod<String>('status');
    if (status == 'downloadable') {
      _update('Descargando Gemini Nano…');
      await nanoChannel.invokeMethod<bool>('download');
      status = await nanoChannel.invokeMethod<String>('status');
    }
    if (status != 'available') {
      _update('Estado de Gemini Nano: $status. Puedes volver a intentarlo.');
      return;
    }
    device = Map<String, dynamic>.from(
      await nanoChannel.invokeMapMethod<String, dynamic>('benchmarkDevice') ??
          {},
    );
    final limit = device['tokenLimit'] as int;
    if (limit <= outputTokens) {
      throw StateError('Ventana de contexto insuficiente: $limit');
    }
    await _save('device.json', device);
    running = true;
    await const DeviceFeedback().keepScreenOn(true);
    try {
      for (final (index, page) in pages.indexed) {
        Map<String, Input>? inputs;
        final fields = (page['missing'] as List? ?? []).cast<String>();
        final reference = page['reference'] as Json;
        // Rotate first position across pages to distribute startup and thermal effects.
        for (var offset = 0; offset < formats.length; offset++) {
          if (pause || !mounted) {
            _update('En pausa. El progreso está guardado.');
            return;
          }
          final format = formats[(index + offset) % formats.length];
          final id = '$index-$format';
          if (rows.containsKey(id)) continue;
          _update(
            'Ficha ${index + 1}/${pages.length} · $format\n${page["url"]}',
          );
          final row = <String, dynamic>{
            'id': id,
            'page': index + 1,
            'format': format,
            'url': page['url'],
            'baseline': page['baseline'],
            'requested': fields,
            'reference': reference,
            'device': device,
            'startedUtc': DateTime.now().toUtc().toIso8601String(),
            'scores': compareFacts(reference, fields, {}),
          };
          final clock = Stopwatch()..start();
          try {
            if (page['skip'] != null || fields.isEmpty) {
              row.addAll({
                'state': 'skipped',
                'reason': page['skip'] ?? 'no_empty_fields',
              });
            } else {
              Future<int> count(String prompt) async =>
                  (await nanoChannel.invokeMethod<int>('benchmarkTokens', {
                    'prompt': prompt,
                    'outputTokens': outputTokens,
                  }))!;
              inputs ??= await fitInputs(page, limit, count);
              final input = inputs[format]!;
              if (input.content.isEmpty) {
                row.addAll({
                  'state': 'skipped',
                  'reason': 'no_source_within_budget',
                });
              } else {
                final prompt = nanoFactsPrompt(fields, input.content);
                row.addAll({
                  'prompt': prompt,
                  'evidence': input.evidence,
                  'inputTokens': await count(prompt),
                  'reservedOutputTokens': outputTokens,
                });
                if (pause || !mounted) {
                  _update('En pausa.');
                  return;
                }
                final inference = Stopwatch()..start();
                List<Object?>? candidates;
                try {
                  candidates = await nanoChannel.invokeListMethod<Object?>(
                    'benchmarkGenerate',
                    {'prompt': prompt, 'outputTokens': outputTokens},
                  );
                } finally {
                  row['inferenceUs'] = inference.elapsedMicroseconds;
                }
                final answers = [
                  for (final c in candidates ?? [])
                    Map<String, dynamic>.from(c as Map),
                ];
                final raw = answers.firstOrNull?['text'] as String? ?? '';
                final audit = inspectNanoFacts(fields, input.evidence, raw);
                row.addAll({
                  'state': 'generated',
                  'candidates': answers,
                  'raw': raw,
                  'responseError': audit.responseError,
                  'accepted': {
                    for (final e in audit.accepted.entries)
                      e.key: {'value': e.value.value, 'quote': e.value.quote},
                  },
                  'rejected': audit.rejected,
                  'scores': compareFacts(reference, fields, audit.accepted),
                });
              }
            }
          } on PlatformException catch (e) {
            row.addAll({
              'state': 'error',
              'errorCode': e.code,
              'message': e.message,
              'details': e.details is Map
                  ? Map<String, dynamic>.from(e.details as Map)
                  : e.details,
            });
            if ({
              'nano_7',
              'nano_8',
              'nano_9',
              'nano_27',
              'nano_30',
            }.contains(e.code)) {
              row['elapsedUs'] = clock.elapsedMicroseconds;
              await _save(
                '$id-${DateTime.now().microsecondsSinceEpoch}.attempt',
                row,
              );
              hasAttempts = true;
              _update(
                'En pausa · ${e.message ?? e.code}. Reanuda cuando el modelo vuelva a estar disponible.',
              );
              return;
            }
          }
          row['elapsedUs'] = clock.elapsedMicroseconds;
          await _save('$id.result', row);
          rows[id] = row;
        }
      }
    } finally {
      running = false;
      await const DeviceFeedback().keepScreenOn(false);
    }
    _update('Prueba terminada. Puedes exportar el informe.');
  }

  Future<void> _export() async {
    final archive = Archive();
    void add(String name, String value) =>
        archive.addFile(ArchiveFile.bytes(name, utf8.encode(value)));
    final ordered = rows.values.toList()
      ..sort((a, b) {
        final pageOrder = (a['page'] as int).compareTo(b['page'] as int);
        if (pageOrder != 0) return pageOrder;
        return formats
            .indexOf(a['format'] as String)
            .compareTo(formats.indexOf(b['format'] as String));
      });
    final attempts = <String>[];
    await for (final f in dir.list()) {
      if (f is File && f.path.endsWith('.attempt')) {
        attempts.add(await f.readAsString());
      }
    }
    add('revision.csv', reviewCsv(ordered));
    add('results.jsonl', ordered.map(jsonEncode).join('\n'));
    add('attempts.jsonl', attempts.join('\n'));
    final score = [for (final f in formats) summarize(ordered, f)];
    add(
      'summary.json',
      const JsonEncoder.withIndent('  ').convert({
        'schema': 1,
        'captureSha256': corpus,
        'inputsSha256': fingerprint,
        'pages': pages.length,
        'plannedSlots': pages.length * 3,
        'completedSlots': rows.length,
        'retryableAttempts': attempts.length,
        'formats': score,
      }),
    );
    final csv = StringBuffer(
      'formato,terminadas,generadas,omitidas,errores,aceptadas,descartadas,respuestas_invalidas,coinciden,difieren,sin_propuesta,sin_referencia,mediana_ms,p95_ms\n',
    );
    for (final s in score) {
      final c = s['scores'] as Map;
      csv.writeln(
        [
          for (final k in [
            'format',
            'completedSlots',
            'generated',
            'skipped',
            'errors',
            'accepted',
            'rejected',
            'invalidResponses',
          ])
            s[k],
          for (final k in ['match', 'different', 'missing', 'unverified'])
            c[k] ?? 0,
          for (final k in ['inferenceMedianUs', 'inferenceP95Us'])
            s[k] == null ? '' : (s[k] as int) / 1000,
        ].join(','),
      );
    }
    add('comparativa.csv', csv.toString());
    final saved = await const MethodChannel('holybeans/ble-diagnostics')
        .invokeMethod<bool>('save', {
          'bytes': Uint8List.fromList(ZipEncoder().encode(archive)),
          'mime': 'application/zip',
          'name': 'HolyBeans-Nano-${rows.length}-resultados.zip',
        });
    _update(
      saved == true
          ? 'Informe exportado.'
          : 'Exportación cancelada. El progreso sigue guardado.',
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('HolyBeans Nano Lab')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Text(
            'Comparar tres formatos',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          Text(
            '${pages.length} fichas guardadas · descripción, texto ampliado y HTML simplificado. Mantén la app abierta durante la prueba.',
          ),
          const SizedBox(height: 16),
          LinearProgressIndicator(value: total == 0 ? 0 : rows.length / total),
          Text('${rows.length} de $total combinaciones guardadas'),
          const SizedBox(height: 16),
          Text(message),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy || pages.isEmpty || rows.length == total
                ? null
                : () => _action(_run),
            child: Text(
              rows.isEmpty
                  ? 'Iniciar (descargar Nano si hace falta)'
                  : 'Continuar prueba',
            ),
          ),
          if (running)
            TextButton(
              onPressed: () => setState(() {
                pause = true;
                message = 'Pausando al terminar la consulta actual…';
              }),
              child: const Text('Pausar'),
            ),
          if (rows.isNotEmpty || hasAttempts)
            OutlinedButton(
              onPressed: busy ? null : () => _action(_export),
              child: const Text('Guardar informe ZIP'),
            ),
          for (final f in formats)
            if (rows.isNotEmpty)
              Builder(
                builder: (_) {
                  final s = summarize(rows.values, f);
                  return ListTile(
                    title: Text(
                      {
                        'description': 'Descripción actual',
                        'text': 'Texto ampliado',
                        'html': 'HTML simplificado',
                      }[f]!,
                    ),
                    subtitle: Text(
                      '${s["generated"]} respuestas · ${(s["scores"] as Map)["match"] ?? 0} coincidencias con referencia · mediana ${s["inferenceMedianUs"] == null ? "—" : "${((s["inferenceMedianUs"] as int) / 1000).round()} ms"}',
                    ),
                  );
                },
              ),
        ],
      ),
    ),
  );
}

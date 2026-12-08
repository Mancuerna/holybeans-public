import 'dart:math' as math;

import 'package:holybeans/domain/nano_import.dart';

typedef Json = Map<String, dynamic>;
const formats = ['description', 'text', 'html'];
const outputTokens = 512;

class Input {
  const Input(this.content, this.evidence);
  final String content;
  final String evidence;
}

/// Both expanded variants retain exactly the same prefix of semantic blocks.
/// Use complete blocks and count the full instructions, quoting and payload.
Future<Map<String, Input>> fitInputs(
  Json page,
  int limit,
  Future<int> Function(String) count,
) async {
  final fields = (page['missing'] as List).cast<String>();
  final description = page['description'] as String;
  final blocks = (page['blocks'] as List).cast<Json>();
  final budget = limit - outputTokens;
  Future<bool> fits(String s) async =>
      s.length <= limit * 12 &&
      await count(nanoFactsPrompt(fields, s)) <= budget;
  var low = 0;
  var high = blocks.length;
  Input expanded(int n, bool html) {
    final parts = blocks.take(n);
    final text = parts.map((b) => b['text']).join('\n');
    return Input(html ? parts.map((b) => b['html']).join('\n') : text, text);
  }

  while (low < high) {
    final mid = (low + high + 1) ~/ 2;
    if (await fits(expanded(mid, true).content) &&
        await fits(expanded(mid, false).content)) {
      low = mid;
    } else {
      high = mid - 1;
    }
  }
  // The baseline stays byte-for-byte identical when it fits.
  var desc = description;
  while (desc.isNotEmpty && !await fits(desc)) {
    desc = desc.substring(0, desc.length * 3 ~/ 4);
  }
  return {
    'description': Input(desc, desc),
    'text': expanded(low, false),
    'html': expanded(low, true),
  };
}

String normalized(String s) {
  var text = s.toLowerCase().trim();
  const equivalents = {
    'lavado': 'washed',
    'gesha': 'geisha',
    'méxico': 'mexico',
    'etiopía': 'ethiopia',
    'brasil': 'brazil',
    'kenia': 'kenya',
  };
  text = equivalents[text] ?? text;
  return text.replaceAll(RegExp(r'\s+'), ' ');
}

bool referenceMatches(String key, String a, String b) {
  if (key != 'tastingNotes') return normalized(a) == normalized(b);
  String notes(String s) {
    final parts =
        s
            .split(RegExp(r'[,;|]'))
            .map((n) => normalized(n).replaceFirst(RegExp(r'^(and|y) '), ''))
            .where((n) => n.isNotEmpty)
            .toList()
          ..sort();
    return parts.join('|');
  }

  return notes(a) == notes(b);
}

Map<String, Object?> compareFacts(
  Json reference,
  List<String> fields,
  Map<String, NanoFact> facts,
) => {
  for (final field in {...fields.where(reference.containsKey), ...facts.keys})
    field: !reference.containsKey(field)
        ? 'unverified'
        : !facts.containsKey(field)
        ? 'missing'
        : referenceMatches(
            field,
            facts[field]!.value,
            reference[field] as String,
          )
        ? 'match'
        : 'different',
};

Json summarize(Iterable<Json> rows, String format) {
  final subset = rows.where((r) => r['format'] == format).toList();
  final times = <int>[];
  final counts = <String, int>{};
  var accepted = 0;
  var rejected = 0;
  var invalid = 0;
  var generated = 0;
  for (final r in subset) {
    if (r['state'] == 'generated') {
      generated++;
      times.add(r['inferenceUs'] as int);
      accepted += (r['accepted'] as Map).length;
      rejected += (r['rejected'] as Map).length;
      if (r['responseError'] != null) invalid++;
    }
    for (final v in (r['scores'] as Map? ?? {}).values.cast<String>()) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
  }
  times.sort();
  int? percentile(double p) =>
      times.isEmpty ? null : times[math.max(0, (times.length * p).ceil() - 1)];
  final matched = counts['match'] ?? 0;
  final different = counts['different'] ?? 0;
  final missing = counts['missing'] ?? 0;
  return {
    'format': format,
    'completedSlots': subset.length,
    'generated': generated,
    'skipped': subset.where((r) => r['state'] == 'skipped').length,
    'errors': subset.where((r) => r['state'] == 'error').length,
    'accepted': accepted,
    'rejected': rejected,
    'invalidResponses': invalid,
    'scores': counts,
    'exactMatchesAmongAcceptedWithReference': matched + different == 0
        ? null
        : matched / (matched + different),
    'coverageOfReferenceGaps': matched + different + missing == 0
        ? null
        : matched / (matched + different + missing),
    'inferenceMedianUs': times.isEmpty
        ? null
        : ((times[(times.length - 1) ~/ 2] + times[times.length ~/ 2]) / 2)
              .round(),
    'inferenceP95Us': percentile(.95),
  };
}

String reviewCsv(Iterable<Json> rows) {
  String cell(Object? value) {
    var s = value?.toString() ?? '';
    if (RegExp(r'^\s*[=+@-]|^[\t\r]').hasMatch(s)) s = "'$s";
    return '"${s.replaceAll('"', '""')}"';
  }

  final output = StringBuffer(
    'pagina,url,formato,campo,valor,cita,motivo_descarte,referencia,comparacion\n',
  );
  for (final r in rows) {
    final accepted = r['accepted'] as Map? ?? {};
    final rejected = r['rejected'] as Map? ?? {};
    final refs = r['reference'] as Map;
    final scores = r['scores'] as Map;
    for (final key in {...accepted.keys, ...rejected.keys, ...scores.keys}) {
      final discard = rejected[key] as Map?;
      final submitted = discard?['submitted'];
      final fact =
          accepted[key] as Map? ?? (submitted is Map ? submitted : null);
      output.writeln(
        [
          r['page'],
          r['url'],
          r['format'],
          key,
          fact?['value'],
          fact?['quote'],
          discard?['reason'],
          refs[key],
          scores[key],
        ].map(cell).join(','),
      );
    }
  }
  return output.toString();
}

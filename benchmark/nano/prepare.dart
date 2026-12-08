// Build the packaged benchmark inputs from the frozen HTML and reference JSON.
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

const _tags = {
  'article',
  'section',
  'h1',
  'h2',
  'h3',
  'h4',
  'h5',
  'h6',
  'p',
  'ul',
  'ol',
  'li',
  'dl',
  'dt',
  'dd',
  'table',
  'thead',
  'tbody',
  'tr',
  'th',
  'td',
  'strong',
  'b',
  'br',
};

String _clean(Node node) {
  const escape = HtmlEscape(HtmlEscapeMode.element);
  if (node is Text) {
    return escape.convert(node.data.replaceAll(RegExp(r'\s+'), ' '));
  }
  if (node is! Element) return '';
  final tag = node.localName;
  if (tag == 'img') {
    final alt = node.attributes['alt']?.trim() ?? '';
    if (alt.isNotEmpty) return '<span>${escape.convert(alt)}</span> ';
    if (node.parent?.classes.contains('icon-with-text__item') == true) {
      final file =
          Uri.tryParse(node.attributes['src'] ?? '')?.pathSegments.lastOrNull ??
          '';
      final label = file
          .split('.')
          .first
          .replaceFirst(RegExp(r'_[0-9a-f-]{36}$'), '')
          .replaceAll('_', ' ');
      return '<span>${escape.convert(label)}</span> ';
    }
    return '';
  }
  final inner = node.nodes.map(_clean).join().trim();
  if (tag == 'br') return '<br>';
  if (inner.isEmpty) return '';
  return _tags.contains(tag) ? '<$tag>$inner</$tag> ' : '$inner ';
}

List<Map<String, String>> pairedBlocks(String source, String description) {
  final doc = html.parse(source);
  final main = doc.querySelector('main, [role=main]') ?? doc.body!;
  for (final node in main.querySelectorAll(
    'script,style,svg,noscript,nav,footer,header nav,button,input,select,iframe,template,[hidden],[aria-hidden=true],product-recommendations,.related,.related-products,.product-recommendations,.upsells,.cart-drawer',
  )) {
    node.remove();
  }
  final blocks = <Map<String, String>>[];
  final seen = <String>{};
  void add(String markup) {
    final spaced = markup.replaceAllMapped(
      RegExp(r'<br>|</(?:td|th|p|li|dt|dd|tr|h[1-6])>'),
      (m) => ' ${m[0]} ',
    );
    final text =
        html
            .parseFragment(spaced)
            .text
            ?.replaceAll(RegExp(r'\s+'), ' ')
            .trim() ??
        '';
    if (text.isNotEmpty && seen.add(text)) {
      blocks.add({'html': markup, 'text': text});
    }
  }

  if (description.isNotEmpty) {
    add(
      '<p>${const HtmlEscape(HtmlEscapeMode.element).convert(description)}</p>',
    );
  }
  // Walk topmost semantic blocks so a table or definition list keeps its hierarchy.
  void visit(Element e) {
    if (_tags.contains(e.localName) &&
        !{'section', 'article'}.contains(e.localName)) {
      add(_clean(e));
    } else if (e.children.isEmpty ||
        e.children.every(
          (c) => {
            'span',
            'a',
            'em',
            'img',
            'b',
            'strong',
            'br',
          }.contains(c.localName),
        )) {
      add(_clean(e));
    } else {
      for (final child in e.nodes) {
        if (child is Element) {
          visit(child);
        } else if (child is Text && child.data.trim().isNotEmpty) {
          add(_clean(child));
        }
      }
    }
  }

  visit(main);
  return blocks;
}

void main(List<String> args) {
  final bytes = File(args[0]).readAsBytesSync();
  final archive = TarDecoder().decodeBytes(gzip.decode(bytes));
  final pages = jsonDecode(
    utf8.decode(archive.findFile('manifest.json')!.content),
  ) as List;
  final refs = jsonDecode(File(args[1]).readAsStringSync()) as Map;
  if (pages.length != 123 || pages.map((p) => p['url']).toSet().length != 123) {
    throw StateError('Expected the 123 distinct captures');
  }
  final inputs = <Map<String, Object?>>[];
  for (final item in pages.cast<Map<String, dynamic>>()) {
    final url = item['url'] as String;
    final row = <String, Object?>{'url': url, 'reference': refs[url] ?? {}};
    try {
      final capture = archive.findFile(item['file'] as String? ?? '');
      if (capture == null) throw const FormatException('Capture unavailable');
      final source = utf8.decode(capture.content);
      final product = parseRoasterProduct(
        source,
        Uri.parse(item['resolvedUrl'] as String? ?? url),
        spanish: true,
      );
      row.addAll({
        'baseline': product.bean.toJson(),
        'missing': missingNanoFields(product),
        'description': product.description,
        'blocks': pairedBlocks(source, product.description),
      });
    } on FormatException catch (e) {
      row['skip'] = e.message;
    }
    inputs.add(row);
  }
  final out = File(args[2])..parent.createSync(recursive: true);
  out.writeAsBytesSync(
    gzip.encode(
      utf8.encode(
        jsonEncode({
          'schema': 1,
          'captureSha256': sha256.convert(bytes).toString(),
          'pages': inputs,
        }),
      ),
    ),
  );
  stdout.writeln(
    'Prepared ${inputs.length} pages, ${inputs.where((p) => p.containsKey("skip")).length} baseline failures.',
  );
}

part of 'roaster_product.dart';

final _noteSeparator = RegExp(
  r'\s*[,;|·]\s*(?:(?:and|y)\s+)?',
  caseSensitive: false,
);

List<String> _splitNotes(String text) {
  final notes = <String>[];
  for (final item in text.split(_noteSeparator)) {
    final note = item.trim().replaceFirst(RegExp(r'\.$'), '');
    if (note.isEmpty) continue;
    final pair = note.split(RegExp(r'\s+(?:and|y|&)\s+', caseSensitive: false));
    if (pair.length == 2 && pair.every(_knownNote)) {
      notes.addAll(pair);
    } else {
      notes.add(note);
    }
  }
  return notes;
}

final _introducedNotes = RegExp(
  r'\b(tastes? like|tasting notes of|notas de cata de|notas que evocan|notas a|'
  r'notas de|sabores a|sabor:|recuerda (?:a la|al|a))\s*:?\s+'
  r'([^.;!?\n]{2,100}?)(?=,\s+(?:con (?:una? |su )|dan como resultado)|[.;!?\n]|$)',
  caseSensitive: false,
);

String? _explicitNotes(String description) {
  // Some shops escape an ampersand twice in the JSON description.
  final text = description.replaceAll('&amp;', '&');
  for (final match in _introducedNotes.allMatches(text)) {
    final value = match[2]!.trim();
    // Generic “notas de” can also introduce shipping or preparation instructions.
    if ({'notas de', 'sabor:'}.contains(match[1]!.toLowerCase()) &&
        !_splitNotes(value)
            .any((note) => flavorNoteTone(note) != null || _knownNote(note))) {
      continue;
    }
    if (!_embeddedLabel.hasMatch(value)) return value;
  }
  return null;
}

const _otherNotes = {
  'melon',
  'melón',
  'red fruits',
  'red apple',
  'frutos rojos',
  'panela',
  'frutas tropicales',
  'cranberry',
  'cranberries',
  'syrup',
};

bool _knownNote(String value) {
  final note = value.toLowerCase();
  if (recognizeFlavorNote(note) != null || _otherNotes.contains(note)) {
    return true;
  }
  return note.endsWith('s') &&
      recognizeFlavorNote(note.substring(0, note.length - 1)) != null;
}

const _copySelector =
    '[itemprop="description"], .product__description, '
    '.product-description, .woocommerce-product-details__short-description, '
    '.wp-block-woocommerce-product-summary, #tab-description';

// Keep field boundaries when a shop prints one fact per line or table row.
String _descriptionText(Node root) {
  final out = StringBuffer();
  void visit(Node node) {
    if (node is Text) {
      out.write(node.data);
      return;
    }
    final tag = node is Element ? node.localName : null;
    if (const {'script', 'style', 'template'}.contains(tag)) return;
    final block = const {
      'p',
      'div',
      'br',
      'li',
      'td',
      'th',
      'tr',
    }.contains(tag);
    if (block) out.writeln();
    node.nodes.forEach(visit);
    if (block) out.writeln();
  }

  visit(root);
  return out.toString().trim();
}

({String evidence, List<String> notes}) _productCopy(
  Element? body,
  _Json product,
  String? socialDescription,
) {
  final descriptions = <String>{};
  final bareLists = <String>{};
  final paragraphs = <Element>{};
  for (final section
      in body?.querySelectorAll(
            '$_copySelector, .product-details rte-formatter, product-info .rte, '
            '.product__info-container .rte',
          ) ??
          <Element>[]) {
    paragraphs.addAll(section.querySelectorAll('p'));
  }
  final details = <String>{};
  for (final p in paragraphs) {
    if (p.querySelector('a,button') != null) continue;
    final text = _text(_cellText(p));
    if (text == null) continue;
    details.add(text);
    if (text.length > 150) continue;
    final list = text.replaceFirst(RegExp(r'\.$'), '');
    final parts = _splitNotes(list);
    if (parts.length >= 2 && parts.every(_knownNote)) bareLists.add(list);
  }
  final markup = product['description'];
  if (markup is String) {
    descriptions.add(_descriptionText(html.parseFragment(markup)));
  }
  for (final block in body?.querySelectorAll(_copySelector) ?? <Element>[]) {
    descriptions.add(_descriptionText(block));
  }
  if (socialDescription != null) descriptions.add(socialDescription);
  final explicit = descriptions.map(_explicitNotes).nonNulls.firstOrNull;
  final evidence = {...details, ...descriptions.map(_text).nonNulls}.join('\n');
  return (
    evidence: evidence.substring(0, math.min(3200, evidence.length)),
    notes: _splitNotes(explicit ?? bareLists.singleOrNull ?? ''),
  );
}

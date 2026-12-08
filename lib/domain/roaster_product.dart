import 'dart:convert';
import 'dart:math' as math;

import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/https_link.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

part 'roaster_variants.dart';

typedef BagOffer = ({double? grams, double? price, String? currency});
typedef _Json = Map<String, Object?>;

class RoasterProduct {
  const RoasterProduct(
    this.bean,
    this.offers,
    this.imageUrl, {
    this.description = '',
    this.multipleOrigins = false,
  });
  final String description;
  final bool multipleOrigins;
  final SharedBean bean;
  final List<BagOffer> offers;
  final String? imageUrl;

  SharedBean forBag(BagOffer? offer) => SharedBean(
    name: bean.name,
    roaster: bean.roaster,
    origins: bean.origins,
    flavorNotes: bean.flavorNotes,
    shopUrl: bean.shopUrl,
    roastLevel: bean.roastLevel,
    decaf: bean.decaf,
    roastDate: bean.roastDate,
    photo: bean.photo,
    bagGrams: offer?.grams,
    priceCents: offer?.currency == 'EUR' && offer?.price != null
        ? (offer!.price! * 100).round()
        : null,
  );
}

Iterable<_Json> _objects(Object? value) sync* {
  if (value is _Json) yield value;
  if (value is List<Object?>) yield* value.whereType<_Json>();
}

String? _text(Object? value) {
  if (value is! String) return null;
  final text = value.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.isEmpty ? null : text;
}

bool _type(_Json node, String type) {
  final types = node['@type'];
  return types == type || types is List<Object?> && types.contains(type);
}

typedef _ListedOffer = ({String? variantId, BagOffer bag});

final _variantParam = RegExp(r'(?:^|&)variant=(\d+)(?:&|$)');

Iterable<_ListedOffer> _offers(_Json product) sync* {
  for (final variant in _objects(product['hasVariant'])) {
    yield* _offers(variant);
  }
  for (final offer in _objects(product['offers'])) {
    if (_type(offer, 'AggregateOffer')) {
      yield* _offers(offer);
      continue;
    }
    final specs = _objects(offer['priceSpecification'])
        .where((s) => s['referenceQuantity'] == null && s['priceType'] == null);
    final priced = offer['price'] != null ? offer : specs.singleOrNull;
    final raw = priced?['price'];
    final parsed = double.tryParse(raw.toString().replaceAll(',', '.'));
    final price =
        parsed != null && parsed.isFinite && parsed >= 0 && parsed < 1e9
        ? parsed
        : null;
    final currency = _text(priced?['priceCurrency'] ?? offer['priceCurrency'])
        ?.toUpperCase();
    final grams = [
      offer['name'],
      offer['sku'],
      product['size'],
      product['name'],
    ].map(_grams).nonNulls.firstOrNull;
    if (grams != null || price != null && currency != null) {
      final link = Uri.tryParse(_text(offer['url'] ?? product['url']) ?? '');
      yield (
        variantId: _variantParam.firstMatch(link?.query ?? '')?[1],
        bag: (grams: grams, price: price, currency: currency),
      );
    }
  }
}

const _labels = {
  'country': 'country',
  'origin': 'country',
  'origen': 'country',
  'país': 'country',
  'region': 'region',
  'región': 'region',
  'farm': 'farm',
  'finca': 'farm',
  'producer': 'producer',
  'productor': 'producer',
  'productores': 'producer',
  'producers': 'producer',
  'variety': 'variety',
  'varieties': 'variety',
  'varietal': 'variety',
  'variedad': 'variety',
  'variedades': 'variety',
  'process': 'process',
  'processing': 'process',
  'proceso': 'process',
  'nota de cata': 'notes',
  'notas de cata': 'notes',
  'tasting notes': 'notes',
  'flavour notes': 'notes',
  'flavor notes': 'notes',
  'notas': 'notes',
  'roast level': 'roast',
  'nivel de tueste': 'roast',
  'altitude': 'altitude',
  'elevation': 'altitude',
  'altitud': 'altitude',
  'altura': 'altitude',
  'harvest': 'harvest',
  'cosecha': 'harvest',
};

String? _fieldKey(String? label) =>
    _labels[label?.trim().toLowerCase().replaceFirst(RegExp(r':$'), '').trim()];

bool isRoasterFieldLabel(String value) => _fieldKey(value) != null;

final _navigationText = RegExp(
  r'^(?:ver|mostrar|leer|consultar|see|show|view|read)\s|[↓→]$',
  caseSensitive: false,
);
final _embeddedLabel = RegExp(
  r'\b(?:region|región|origen|country|variedad|variety|proceso|process|altitud|altitude|finca|producer|productor|notas de cata)\s*:',
  caseSensitive: false,
);

String _cellText(Node node) {
  if (node is Text) return node.data;
  if (node is! Element) return '';
  if (node.localName == 'br') return '\n';
  return node.nodes.map(_cellText).join();
}

String? _adjacentValue(Element label) {
  final parent = label.parent;
  if (parent == null) return null;
  final siblings = parent.nodes;
  final parts = <String>[];
  for (var i = siblings.indexOf(label) + 1; i < siblings.length; i++) {
    final node = siblings[i];
    if (node is Element &&
        (node.localName == 'br' || _fieldKey(node.text) != null)) {
      break;
    }
    final value = _text(
      _cellText(node)
          .trim()
          .split('\n')
          .map((s) => s.trim())
          .where((s) => s.isNotEmpty)
          .join(', '),
    );
    if (value != null) parts.add(value);
    // A definition, table cell, or heading's body is already a whole value.
    if (node is Element &&
        const {'dd', 'td', 'th', 'div', 'p', 'li'}.contains(node.localName)) {
      break;
    }
  }
  return parts.isEmpty ? null : parts.join(' ');
}

// Keep short, explicitly introduced tasting notes from the product description.
String? _descriptionNotes(String? description) {
  if (description == null) return null;
  final text = html.parseFragment(description).text ?? '';
  final match = RegExp(
    r'\b(?:tastes? like|tasting notes of|notas de cata de|recuerda (?:a la|al|a))\s+([^.;!?\n]{2,100})(?:[.;!?]|$)',
    caseSensitive: false,
  ).firstMatch(text);
  return match?.group(1)?.trim();
}

_Json _structuredProduct(Document doc, Uri url) {
  final products = <_Json>[];
  for (final script in doc.querySelectorAll(
    'script[type="application/ld+json"]',
  )) {
    try {
      for (final root in _objects(jsonDecode(script.text))) {
        products.addAll(
          [
            root,
            ..._objects(root['@graph']),
          ].where((n) => _type(n, 'Product') || _type(n, 'ProductGroup')),
        );
      }
    } on FormatException {
      continue;
    }
  }
  final matching = products.where((p) {
    final link = Uri.tryParse(_text(p['url']) ?? '');
    return link != null &&
        link.path.isNotEmpty &&
        url.resolveUri(link).path == url.path;
  });
  final candidates = matching.isEmpty ? products : matching;
  if (matching.isEmpty && candidates.map((p) => p['name']).toSet().length > 1) {
    throw const FormatException('Several products');
  }
  return candidates.where((p) => _type(p, 'ProductGroup')).firstOrNull ??
      candidates.firstOrNull ??
      {};
}

Map<String, Set<String>> _readFields(_Json product, Element? body) {
  final fields = <String, Set<String>>{};
  void field(String? label, String? raw) {
    final key = _fieldKey(label);
    final value = _text(raw?.replaceFirst(RegExp(r'^\s*:\s*'), ''));
    if (key != null &&
        value != null &&
        value.length <= 240 &&
        _fieldKey(value) == null &&
        !_navigationText.hasMatch(value) &&
        !_embeddedLabel.hasMatch(value)) {
      fields.putIfAbsent(key, () => {}).add(value);
    }
  }

  for (final pair in _objects(product['additionalProperty'])) {
    field(_text(pair['name']), _text(pair['value']));
  }
  if (body != null) {
    // Some Shopify themes print the value next to a named pictogram.
    // Scope these pairs to the current product, excluding recommendation cards.
    final info = body.querySelector('.product__info-container');
    for (final item
        in info?.querySelectorAll('li.icon-with-text__item') ?? <Element>[]) {
      final image = item.querySelector('img');
      final src = Uri.tryParse(image?.attributes['src'] ?? '');
      final filename = src?.pathSegments.lastOrNull ?? '';
      final label = filename
          .replaceFirst(
            RegExp(
              r'(?:_[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})?\.[a-z0-9]+$',
              caseSensitive: false,
            ),
            '',
          )
          .replaceAll('_', ' ');
      final alt = image?.attributes['alt'];
      field(
        _fieldKey(alt) != null ? alt : label,
        item.querySelector('.inline-richtext')?.text,
      );
    }
    for (final element in body.querySelectorAll(
      'dt,th,td,h3,h4,h5,h6,span,strong,b,label,p,li,summary',
    )) {
      final label = element.text.trim();
      if (_fieldKey(label) != null) {
        field(label, _adjacentValue(element));
      } else if (label.contains(':') && element.children.isEmpty) {
        final colon = label.indexOf(':');
        field(label.substring(0, colon), label.substring(colon + 1));
      } else if (element.localName == 'p' || element.localName == 'li') {
        // Read each printed line separately, including text outside inline tags.
        final lines = _cellText(element).split('\n');
        for (final line in lines) {
          final colon = line.indexOf(':');
          if (colon > 0) {
            field(line.substring(0, colon), line.substring(colon + 1));
          }
        }
      }
    }
  }
  return fields;
}

RoasterProduct parseRoasterProduct(
  String source,
  Uri url, {
  required bool spanish,
}) {
  final doc = html.parse(source);
  String? meta(String name) =>
      _text(doc.querySelector('meta[property="$name"]')?.attributes['content']);
  final product = _structuredProduct(doc, url);
  final listed = _offers(product).toList();
  final native = _storeProduct(doc, url, listed);
  final name =
      native.title ??
      _text(product['name']) ??
      _text(doc.querySelector('h1')?.text) ??
      meta('og:title');
  if (name == null) throw const FormatException('Missing product name');
  final brand = product['brand'];
  final roaster =
      _text(brand) ??
      _text(_objects(brand).firstOrNull?['name']) ??
      meta('og:site_name') ??
      '';
  final body = doc.querySelector('main') ?? doc.body;
  final fields = _readFields(product, body);
  if (product.isEmpty &&
      !{'product', 'product.item', 'og:product'}.contains(meta('og:type')) &&
      (doc.querySelector('h1') == null || fields.isEmpty)) {
    throw const FormatException('No product details');
  }
  String? one(String key) => fields[key]?.singleOrNull;
  final process = one('process');
  final altitude =
      RegExp(
        r'^(\d{2,4})(?:\s*[-–]\s*(\d{2,4}))?\s*(?:m|msnm|masl)?$',
        caseSensitive: false,
      ).firstMatch(
        (one('altitude') ?? '').replaceAll(
          RegExp(r'(?<=\d)[.,](?=\d{3}\b)'),
          '',
        ),
      );
  final low = int.tryParse(altitude?[1] ?? '');
  final high = int.tryParse(altitude?[2] ?? '');
  final origin = SharedOrigin(
    country: one('country'),
    region: one('region'),
    farm: one('farm'),
    producer: one('producer'),
    harvest: one('harvest'),
    variety: one('variety'),
    process: switch (process?.toLowerCase()) {
      'washed' || 'lavado' => spanish ? 'Lavado' : 'Washed',
      'natural' => 'Natural',
      _ => process,
    },
    altitudeMeters: low,
    altitudeMaxMeters: high != null && low != null && high > low ? high : null,
  );
  final image = product['image'];
  final firstImage = image is List<Object?> ? image.firstOrNull : image;
  final imagePath =
      _text(firstImage) ??
      _text(_objects(firstImage).firstOrNull?['url']) ??
      meta('og:image');
  final imageUrl = imagePath == null ? null : url.tryResolveLink(imagePath);
  final description =
      [
            html.parseFragment(_text(product['description']) ?? '').text,
            body
                ?.querySelector(
                  '[itemprop="description"], .product__description, .woocommerce-product-details__short-description, #tab-description',
                )
                ?.text,
            meta('og:description'),
          ]
          .whereType<String>()
          .map((s) => s.replaceAll(RegExp(r'\s+'), ' ').trim())
          .where((s) => s.isNotEmpty)
          .toSet()
          .join('\n');
  return RoasterProduct(
    SharedBean(
      name: name,
      roaster: roaster,
      shopUrl: url.toString(),
      origins: origin.isEmpty || (fields['country']?.length ?? 0) > 1
          ? []
          : [origin],
      flavorNotes:
          (one('notes') ??
                  _descriptionNotes(
                    _text(product['description']) ?? meta('og:description'),
                  ))
              ?.split(
                RegExp(r'[,;|]\s*(?:(?:and|y)\s+)?', caseSensitive: false),
              )
              .map((n) => n.trim())
              .where((n) => n.isNotEmpty)
              .toList() ??
          [],
      roastLevel: switch (one('roast')?.toLowerCase()) {
        'light' || 'claro' => 'light',
        'medium' || 'medio' => 'medium',
        'dark' || 'oscuro' => 'dark',
        _ => null,
      },
    ),
    native.offers.isNotEmpty
        ? native.offers
        : listed.map((entry) => entry.bag).toSet().toList(),
    imageUrl,
    description: description.substring(0, math.min(3200, description.length)),
    multipleOrigins: (fields['country']?.length ?? 0) > 1,
  );
}

extension on Uri {
  String? tryResolveLink(String value) {
    final relative = Uri.tryParse(value);
    return relative == null ? null : httpsLink(resolveUri(relative).toString());
  }
}

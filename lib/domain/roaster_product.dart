import 'dart:convert';

import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/https_link.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

typedef BagOffer = ({double? grams, double? price, String? currency});
typedef _Json = Map<String, Object?>;

class RoasterProduct {
  const RoasterProduct(this.bean, this.offers, this.imageUrl);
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

final _weight = RegExp(
  r'(?:^|[^\w.,])(\d+(?:[.,]\d+)?)\s*(kg|gr|g)\b',
  caseSensitive: false,
);

double? _grams(Object? value) {
  final text = _text(value);
  if (text == null) return null;
  final match = _weight.firstMatch(text);
  if (match == null ||
      RegExp(r'\d\s*[x×]\s*\d', caseSensitive: false).hasMatch(text)) {
    return null;
  }
  final grams =
      double.parse(match[1]!.replaceAll(',', '.')) *
      (match[2]!.toLowerCase() == 'kg' ? 1000 : 1);
  return grams > 0 && grams.isFinite ? grams : null;
}

Iterable<BagOffer> _offers(_Json product) sync* {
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
      yield (grams: grams, price: price, currency: currency);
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
  'roast level': 'roast',
  'nivel de tueste': 'roast',
  'altitude': 'altitude',
  'elevation': 'altitude',
  'altitud': 'altitude',
  'harvest': 'harvest',
  'cosecha': 'harvest',
};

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

RoasterProduct parseRoasterProduct(
  String source,
  Uri url, {
  required bool spanish,
}) {
  final doc = html.parse(source);
  String? meta(String name) =>
      _text(doc.querySelector('meta[property="$name"]')?.attributes['content']);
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
  final product =
      candidates.where((p) => _type(p, 'ProductGroup')).firstOrNull ??
      candidates.firstOrNull ??
      {};
  final name =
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
  final fields = <String, Set<String>>{};
  void field(String? label, String? raw) {
    final key =
        _labels[label
            ?.trim()
            .toLowerCase()
            .replaceFirst(RegExp(r':$'), '')
            .trim()];
    final value = _text(raw);
    if (key != null && value != null && value.length <= 240) {
      fields.putIfAbsent(key, () => {}).add(value);
    }
  }

  for (final pair in _objects(product['additionalProperty'])) {
    field(_text(pair['name']), _text(pair['value']));
  }
  final body = doc.querySelector('main') ?? doc.body;
  if (body != null) {
    for (final br in body.querySelectorAll('br')) {
      br.replaceWith(Text(', '));
    }
    for (final element in body.querySelectorAll(
      'dt,th,td,h3,h4,h5,h6,span,strong,b,label,p,li',
    )) {
      final label = element.text.trim();
      if (label.length > 255) continue;
      final colon = label.indexOf(':');
      if (colon > 0 && colon < label.length - 1) {
        field(label.substring(0, colon), label.substring(colon + 1));
      } else if (_labels.containsKey(
        label.replaceFirst(RegExp(r':$'), '').trim().toLowerCase(),
      )) {
        field(label, element.nextElementSibling?.text);
      }
    }
  }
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
              ?.split(RegExp(r'[,;|]'))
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
    _offers(product).toSet().toList(),
    imageUrl,
  );
}

extension on Uri {
  String? tryResolveLink(String value) {
    final relative = Uri.tryParse(value);
    return relative == null ? null : httpsLink(resolveUri(relative).toString());
  }
}

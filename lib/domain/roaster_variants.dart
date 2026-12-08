part of 'roaster_product.dart';

final _weight = RegExp(
  r'(?:^|[^\w.,/])((?:\d+\s+)?\d+/\d+|\d+(?:[.,]\d+)?)\s*(kg|kilos?|kilogramos?|kilograms?|grs?|g|gramos?|grams?|lbs?|pounds?|libras?|oz|ounces?|onzas?)\b',
  caseSensitive: false,
);
final _multipack = RegExp(r'\d\s*[x×]\s*\d', caseSensitive: false);

double? _grams(Object? value) {
  final text = _text(value);
  if (text == null || _multipack.hasMatch(text)) return null;
  final matches = _weight.allMatches(text).toList();
  if (matches.isEmpty) {
    // Some size selectors label one kilogram simply “Kg”.
    return text
            .split(RegExp(r'\s+/\s+'))
            .any(
              (option) =>
                  const {'kg', 'kilo'}.contains(option.trim().toLowerCase()),
            )
        ? 1000
        : null;
  }
  if (matches.length == 1) return _weightInGrams(matches.single);
  if (matches.length != 2) return null;
  // Prefer the printed metric equivalent, e.g. “4oz (114g)”. Reject
  // unrelated sizes rather than treating an option range as a single bag.
  final metric = matches.where((m) => !_imperial(m)).singleOrNull;
  final imperial = matches.where(_imperial).singleOrNull;
  if (metric == null || imperial == null) return null;
  final printed = _weightInGrams(metric);
  final converted = _weightInGrams(imperial);
  return printed != null &&
          converted != null &&
          (printed - converted).abs() <= 1
      ? printed
      : null;
}

bool _imperial(RegExpMatch m) =>
    !const {'k', 'g'}.contains(m[2]![0].toLowerCase());

double? _weightInGrams(RegExpMatch match) {
  final quantity = match[1]!.replaceAll(',', '.').split(RegExp(r'\s+'));
  final whole = quantity.length == 2 ? double.parse(quantity.first) : 0;
  final parts = quantity.last.split('/');
  final amount =
      whole +
      double.parse(parts.first) /
          (parts.length == 1 ? 1 : double.parse(parts.last));
  final factor = switch (match[2]![0].toLowerCase()) {
    'k' => 1000.0,
    'o' => 28.349523125,
    'l' || 'p' => 453.59237,
    _ => 1.0,
  };
  final grams = amount * factor;
  if (!grams.isFinite || grams <= 0) return null;
  return _imperial(match) && grams >= 1 ? grams.roundToDouble() : grams;
}

typedef _StoreProduct = ({String? title, List<BagOffer> offers});

Object? _json(String value) {
  try {
    return jsonDecode(value);
  } on FormatException {
    return null;
  }
}

BagOffer? _bag(double? grams, Object? amount, Object? currency) {
  final price = double.tryParse(amount.toString());
  if (grams == null ||
      price == null ||
      !price.isFinite ||
      price < 0 ||
      price >= 1e9 ||
      currency is! String ||
      !RegExp(r'^[A-Z]{3}$').hasMatch(currency)) {
    return null;
  }
  return (grams: grams, price: price, currency: currency);
}

_StoreProduct _storeProduct(Document doc, Uri url, List<_ListedOffer> listed) {
  for (final script in doc.querySelectorAll('script:not([src])')) {
    final source = script.text;
    if (source.contains('ShopifyAnalytics.meta.currency')) {
      final bags = _shopifyBags(source, url, listed);
      if (bags.isNotEmpty) return (title: null, offers: bags);
    }
    if (script.id == 'wp-script-module-data-@wordpress/interactivity') {
      final bags = _wooBlockBags(source, url);
      if (bags.isNotEmpty) return (title: null, offers: bags);
    }
    if (script.attributes['data-name'] == 'static-context') {
      final page = _squarespaceProduct(source, url);
      if (page != null) return page;
    }
  }
  return (title: null, offers: _wooBags(doc, url));
}

// Shopify's current-page metadata ties the option title and minor-unit price
// to one variant. Other product cards on the page must never supply a size.
List<BagOffer> _shopifyBags(String source, Uri url, List<_ListedOffer> listed) {
  final currency = RegExp(
    r"""ShopifyAnalytics\.meta\.currency\s*=\s*['"]([A-Z]{3})['"]""",
  ).firstMatch(source)?[1];
  // For other minor-unit conventions retain the schema.org decimal offers.
  final useMinorPrice = const {
    'EUR',
    'GBP',
    'USD',
    'CAD',
    'AUD',
    'CHF',
  }.contains(currency);
  final payload = RegExp(r'\bvar meta\s*=\s*(\{[^\n]*\})\s*;')
      .firstMatch(source)?[1];
  final root = payload == null ? null : _json(payload);
  if (root is! _Json || root['product'] is! _Json) return [];
  final product = root['product'] as _Json;
  if (!url.path.endsWith('/products/${product['handle']}')) return [];
  final bags = <BagOffer>{};
  final handled = <String>{};
  var incomplete = false;
  final byId = <String, List<BagOffer>>{};
  for (final entry in listed) {
    if (entry.variantId case final id?) {
      byId.putIfAbsent(id, () => []).add(entry.bag);
    }
  }
  for (final variant in _objects(product['variants'])) {
    final grams = _grams(variant['public_title']);
    final minor = variant['price'];
    final id = variant['id']?.toString();
    final price =
        useMinorPrice && minor is int && minor >= 0 && minor < 100000000000
        ? minor / 100
        : null;
    final native = (grams: grams, price: price, currency: currency);
    if (grams != null && price != null) {
      bags.add(native);
    } else {
      incomplete = true;
      // Only a matching variant ID can supply the missing weight or price.
      final fallback = byId[id] ?? const <BagOffer>[];
      if (fallback.isEmpty && (grams != null || price != null)) {
        bags.add(native);
      }
      for (final offer in fallback) {
        bags.add((
          grams: grams ?? offer.grams,
          price: offer.price ?? price,
          currency: offer.price == null ? currency : offer.currency,
        ));
      }
    }
    if (id != null) handled.add(id);
  }
  if (incomplete) {
    bags.addAll(
      listed.where((e) => !handled.contains(e.variantId)).map((e) => e.bag),
    );
  }
  return bags.toList();
}

_StoreProduct? _squarespaceProduct(String source, Uri url) {
  const marker = 'Static.SQUARESPACE_CONTEXT = ';
  final start = source.indexOf(marker);
  if (start < 0) return null;
  final payload = source.substring(start + marker.length).trim();
  final root = _json(payload.replaceFirst(RegExp(r';$'), ''));
  if (root is! _Json) return null;
  final item = root['item'];
  final product = root['product'];
  if (item is! _Json || item['fullUrl'] != url.path || product is! _Json) {
    return null;
  }
  final bags = <BagOffer>{};
  for (final variant in _objects(product['variants'])) {
    final price = variant[variant['onSale'] == true ? 'salePrice' : 'price'];
    final attributes = variant['attributes'];
    if (price is! _Json || attributes is! _Json) continue;
    final grams = attributes.values.map(_grams).nonNulls.toSet().singleOrNull;
    final bag = _bag(grams, price['decimalValue'], price['currencyCode']);
    if (bag != null) bags.add(bag);
  }
  return (title: _text(item['title']), offers: bags.toList());
}

bool _sameProductUrl(Uri url, Object? link) {
  final path = _text(link);
  final parsed = path == null ? null : Uri.tryParse(path);
  if (parsed == null) return false;
  final other = url.resolveUri(parsed);
  return other.scheme == url.scheme &&
      other.host == url.host &&
      other.port == url.port &&
      other.path == url.path;
}

List<BagOffer> _wooBags(Document doc, Uri url) {
  for (final form in doc.querySelectorAll('form[data-product_variations]')) {
    if (!_sameProductUrl(url, form.attributes['action'])) continue;
    final options = <String, Map<String, String>>{
      for (final select in form.querySelectorAll('select[name]'))
        select.attributes['name']!: {
          for (final option in select.querySelectorAll('option[value]'))
            option.attributes['value']!: option.text,
        },
    };
    final bags = <BagOffer>{};
    for (final variant in _objects(
      _json(form.attributes['data-product_variations']!),
    )) {
      if (variant['is_in_stock'] == false ||
          variant['variation_is_active'] == false) {
        continue;
      }
      final attributes = variant['attributes'];
      if (attributes is! _Json) continue;
      final grams = attributes.entries
          .map((e) => _grams(options[e.key]?[e.value] ?? e.value))
          .nonNulls
          .toSet()
          .singleOrNull;
      final symbol = html
          .parseFragment(_text(variant['price_html']) ?? '')
          .querySelector('.woocommerce-Price-currencySymbol')
          ?.text
          .trim();
      final currency = switch (symbol) {
        '€' => 'EUR',
        '£' => 'GBP',
        _ => null,
      };
      final bag = _bag(grams, variant['display_price'], currency);
      if (bag != null) bags.add(bag);
    }
    if (bags.isNotEmpty) return bags.toList();
  }
  return [];
}

// WooCommerce Blocks publishes the current product alongside recommendations.
// Join its listed variation IDs to prices only when the parent ID also matches.
List<BagOffer> _wooBlockBags(String source, Uri url) {
  final root = _json(source);
  if (root case {
    'state': {
      'woocommerce/products': {
        'productId': final Object productId,
        'products': final _Json products,
        'productVariations': final _Json pricesById,
      },
    },
  }) {
    final product = products[productId.toString()];
    if (product is! _Json || !_sameProductUrl(url, product['permalink'])) {
      return [];
    }
    final bags = <BagOffer>{};
    for (final option in _objects(product['variations'])) {
      final variant = pricesById[option['id'].toString()];
      if (variant is! _Json ||
          variant['parent'].toString() != productId.toString() ||
          variant['is_in_stock'] == false ||
          variant['is_purchasable'] == false) {
        continue;
      }
      final prices = variant['prices'];
      if (prices is! _Json || prices['currency_minor_unit'] is! int) continue;
      final digits = prices['currency_minor_unit'] as int;
      final minor = int.tryParse(prices['price'].toString());
      if (minor == null || digits < 0 || digits > 4) continue;
      final grams = _objects(option['attributes'])
          .map((a) => _grams(a['value']))
          .nonNulls
          .toSet()
          .singleOrNull;
      final bag = _bag(
        grams,
        minor / math.pow(10, digits),
        prices['currency_code'],
      );
      if (bag != null) bags.add(bag);
    }
    return bags.toList();
  }
  return [];
}

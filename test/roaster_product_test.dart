import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/roaster_product.dart';

void main() {
  // Minimal markup from the two live roaster pages. Keep these tests offline.
  final nomad = Uri.parse('https://nomadcoffee.es/products/kii-ab');
  final squareMile = Uri.parse(
    'https://shop.squaremilecoffee.com/products/la-cidra',
  );

  test('Nomad ProductGroup keeps each bag with its own total incl. tax', () {
    final product = parseRoasterProduct(
      '''
      <meta property="og:site_name" content="Nomad Coffee">
      <script type="application/ld+json">{"@graph":[{"@type":"ProductGroup","name":"Kii AB","hasVariant":[
      {"@type":"Product","name":"Kii AB - 1kg / Café en Grano","offers":{"@type":"Offer","priceSpecification":[{"@type":"UnitPriceSpecification","price":92,"priceCurrency":"EUR"}]}},
      {"@type":"Product","name":"Kii AB - 250gr / Máquina Espresso","offers":{"@type":"Offer","priceSpecification":[{"@type":"UnitPriceSpecification","price":23,"priceCurrency":"EUR"}]}}]}]}</script>
      <li><span> Origen </span><span>Kenia</span></li>
      <li><span> Proceso </span><span>Lavado</span></li>
      <li><span> Altitud </span><span>1.310-1.900 MSNM</span></li>
      <li><span> Nota de cata </span><span>Higo deshidratado<br>Bergamota<br>Té negro</span></li>
    ''',
      nomad,
      spanish: false,
    );
    expect(product.bean.name, 'Kii AB');
    expect(product.bean.roaster, 'Nomad Coffee');
    expect(product.bean.origins.single.process, 'Washed');
    expect(product.bean.origins.single.altitudeMeters, 1310);
    expect(product.bean.origins.single.altitudeMaxMeters, 1900);
    expect(product.bean.flavorNotes, [
      'Higo deshidratado',
      'Bergamota',
      'Té negro',
    ]);
    expect(
      product.offers.map((bag) => (bag.grams, product.forBag(bag).priceCents)),
      [(1000, 9200), (250, 2300)],
    );
    expect(product.forBag(null).priceCents, isNull);
    expect(product.forBag(null).bagGrams, isNull);
  });

  test(
    'Square Mile offer SKU sizes and GBP stay distinct from euro inventory',
    () {
      final product = parseRoasterProduct(
        '''
      <script type="application/ld+json">{"@type":"Product","name":"La Cidra","brand":{"name":"Square Mile Coffee Roasters"},
      "offers":[{"@type":"Offer","sku":"La-Cidra-2026-ESP-350g","price":"18.25","priceCurrency":"GBP"},
      {"@type":"Offer","sku":"La-Cidra-2026-ESP-1kg","price":"46.75","priceCurrency":"GBP"}]}</script>
      <div><h5>Country</h5><p>Honduras</p></div><div><h5>Process</h5><p>Washed</p></div>
    ''',
        squareMile,
        spanish: true,
      );
      expect(product.bean.origins.single.process, 'Lavado');
      expect(product.bean.origins.single.country, 'Honduras');
      expect(product.offers.last, (
        grams: 1000.0,
        price: 46.75,
        currency: 'GBP',
      ));
      expect(product.forBag(product.offers.last).priceCents, isNull);
    },
  );

  test('short explicit tasting phrases preserve the source language', () {
    final product = parseRoasterProduct(
      '''
      <meta property="og:type" content="product">
      <meta property="og:description" content="Recuerda al melocotón.">
      <h1>Pacas</h1>
    ''',
      nomad,
      spanish: false,
    );
    expect(product.bean.flavorNotes, ['melocotón']);
    expect(product.bean.origins, isEmpty);
  });

  test('aggregate price range never becomes a bag price', () {
    final product = parseRoasterProduct(
      '''
      <script type="application/ld+json">{"@type":"Product","name":"Bourbon","offers":{"@type":"AggregateOffer","lowPrice":5,"highPrice":20}}</script>
    ''',
      nomad,
      spanish: true,
    );
    expect(product.offers, isEmpty);
    expect(product.bean.origins, isEmpty);
    expect(
      () => parseRoasterProduct('<h1>Home</h1>', nomad, spanish: true),
      throwsFormatException,
    );
  });
}

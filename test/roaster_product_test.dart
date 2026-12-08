import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/roaster_product.dart';

void main() {
  // Minimal markup from the two live roaster pages. Keep these tests offline.
  final nomad = Uri.parse('https://nomadcoffee.es/products/kii-ab');
  final squareMile = Uri.parse(
    'https://shop.squaremilecoffee.com/products/la-cidra',
  );

  test('choosing a bag preserves the reviewed coffee details', () {
    const product = RoasterProduct(
      SharedBean(
        name: 'Decaf',
        roaster: 'Test',
        decaf: true,
        roastDate: '2026-12-01',
      ),
      [(grams: 250.0, price: 18.0, currency: 'EUR')],
      null,
    );
    expect(product.forBag(product.offers.single).toJson(), {
      ...product.bean.toJson(),
      'bagGrams': 250.0,
      'price': 18.0,
    });
  });
  test('reads Tennessee pictograms within the product details', () {
    final product = parseRoasterProduct(
      '''<main><h1>Tennessee</h1>
      <section class="product__info-container"><ul>
      <li class="icon-with-text__item"><img src="/files/Origen_8d3cfeaf-e454-4771-a3bc-acc29b701245.png?v=1"><span class="inline-richtext">Ecuador</span></li>
      <li class="icon-with-text__item"><img src="/Varietal.png"><span class="inline-richtext">Wush Wush</span></li>
      <li class="icon-with-text__item"><img src="/Process.png"><span class="inline-richtext">Washed Experimental</span></li>
      <li class="icon-with-text__item"><img src="/Flavour_notes.png"><span class="inline-richtext">Tropical Fruit, Cacao, and Liqueur</span></li>
      </ul></section><aside><li class="icon-with-text__item"><img src="/Origen.png"><span class="inline-richtext">Kenya</span></li></aside></main>''',
      Uri.parse(
        'https://brewingdealers.com/products/tennessee-wushwush-ecuador',
      ),
      spanish: true,
    );
    expect(product.bean.origins.single.toJson(), {
      'country': 'Ecuador',
      'variety': 'Wush Wush',
      'process': 'Washed Experimental',
    });
    expect(product.bean.flavorNotes, ['Tropical Fruit', 'Cacao', 'Liqueur']);
  });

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
  test(
    'reads inline text and never treats the next heading or action as a value',
    () {
      final product = parseRoasterProduct(
        '''
      <h1>La Pila</h1>
      <p><strong>Origin:</strong><strong>Region:</strong><br>
      <strong>Variety</strong>: Bourbon, <em>Caturra</em><br>
      <strong>Process:</strong> Washed<br></p>
      <dl><dt>Notas de cata</dt><dd><a href="#notes">Ver notas de cata ↓</a></dd></dl>
    ''',
        nomad,
        spanish: true,
      );
      final origin = product.bean.origins.single;
      expect(origin.country, isNull);
      expect(origin.region, isNull);
      expect(origin.variety, 'Bourbon, Caturra');
      expect(origin.process, 'Lavado');
      expect(product.bean.flavorNotes, isEmpty);
    },
  );

  test(
    'Shopify keeps a size with its own variant price and product handle',
    () {
      const source = '''
      <meta property="og:type" content="product"><h1>Kii AB</h1>
      <script>window.ShopifyAnalytics.meta.currency = 'EUR';
      var meta = {"product":{"handle":"kii-ab","variants":[{"price":5100,"public_title":"Kg / Grano"},{"price":1400,"public_title":"250 gramos / Grano"},{"price":5100,"public_title":"1 kilo / Molido"}]}};
      </script>
    ''';
      final product = parseRoasterProduct(source, nomad, spanish: true);
      expect(product.offers, [
        (grams: 1000.0, price: 51.0, currency: 'EUR'),
        (grams: 250.0, price: 14.0, currency: 'EUR'),
      ]);
      expect(
        parseRoasterProduct(source, squareMile, spanish: false).offers,
        isEmpty,
      );
    },
  );

  test(
    'WooCommerce uses the visible option label, current total and currency',
    () {
      final product = parseRoasterProduct(
        '''
      <meta property="og:type" content="product"><h1>Pink Bourbon</h1>
      <form action="/products/kii-ab" data-product_variations='[
      {"attributes":{"attribute_peso":"1-4kg"},"display_price":12,"display_regular_price":15,"price_html":"&lt;span class=woocommerce-Price-currencySymbol&gt;€&lt;/span&gt;","weight":"1.032"},
      {"attributes":{"attribute_peso":"whole"},"display_price":38,"is_in_stock":false}
      ]'><select name="attribute_peso"><option value="1-4kg">1/4 kg</option><option value="whole">1 kg</option></select></form>
    ''',
        nomad,
        spanish: true,
      );
      expect(product.offers, [(grams: 250.0, price: 12.0, currency: 'EUR')]);
    },
  );

  test('WooCommerce Blocks joins only current product variation IDs', () {
    final product = parseRoasterProduct(
      '''
      <meta property="og:type" content="product"><h1>Santa María</h1>
      <script id="wp-script-module-data-@wordpress/interactivity" type="application/json">
      {"state":{"woocommerce/products":{"productId":17,"products":{"17":{"permalink":"/products/kii-ab","variations":[
      {"id":22,"attributes":[{"value":"250g"}]},{"id":23,"attributes":[{"value":"1kg"}]}]}},
      "productVariations":{"22":{"parent":17,"prices":{"price":"1500","currency_code":"EUR","currency_minor_unit":2}},
      "23":{"parent":99,"prices":{"price":"900","currency_code":"EUR","currency_minor_unit":2}}}}}}</script>
    ''',
      nomad,
      spanish: true,
    );
    expect(product.offers, [(grams: 250.0, price: 15.0, currency: 'EUR')]);
  });

  test(
    'Squarespace reads the current item and sale price from the same row',
    () {
      final product = parseRoasterProduct(
        '''
      <meta property="og:type" content="product"><h1>Catalogue</h1>
      <script data-name="static-context">Static.SQUARESPACE_CONTEXT = {"item":{"title":"ZOQUE","fullUrl":"/products/kii-ab"},
      "product":{"variants":[{"onSale":true,"price":{"decimalValue":"18.00","currencyCode":"EUR"},
      "salePrice":{"decimalValue":"16.00","currencyCode":"EUR"},"attributes":{"Tamaño":"250 gr"}}]}};</script>
    ''',
        nomad,
        spanish: true,
      );
      expect(product.bean.name, 'ZOQUE');
      expect(product.offers, [(grams: 250.0, price: 16.0, currency: 'EUR')]);
    },
  );
  test(
    'mixed sizes retain their own prices and the printed metric equivalent',
    () {
      final product = parseRoasterProduct(
        '''
      <meta property="og:type" content="product"><h1>Las Perlitas</h1>
      <script>window.ShopifyAnalytics.meta.currency = 'USD';
      var meta = {"product":{"handle":"kii-ab","variants":[{"price":2700,"public_title":"250g"},{"price":7500,"public_title":"2lb"},{"price":17000,"public_title":"5 pounds"},{"price":1900,"public_title":"4oz (114g)"},{"price":1200,"public_title":"8 ounces"},{"price":5000,"public_title":"1 1/2 lb"},{"price":6000,"public_title":"2 oz (250g)"},{"price":3000,"public_title":"sample pack"},{"price":"?","public_title":"1kg"}]}};
      </script>
    ''',
        nomad,
        spanish: true,
      );
      expect(product.offers.map((b) => (b.grams, b.price)), [
        (250, 27),
        (907, 75),
        (2268, 170),
        (114, 19),
        (227, 12),
        (680, 50),
        (null, 60),
        (null, 30),
        (1000, null),
      ]);
      expect(
        product.offers.every(
          (b) => b.currency == 'USD' && product.forBag(b).priceCents == null,
        ),
        isTrue,
      );
    },
  );

  test(
    'matches decimal schema prices by variant ID when minor units are unknown',
    () {
      final product = parseRoasterProduct(
        '''
      <script type="application/ld+json">{"@type":"Product","name":"Rudder Blend","offers":[
      {"url":"?variant=22","price":3520,"priceCurrency":"JPY"},
      {"url":"?discount=%FF&variant=11","price":1760,"priceCurrency":"JPY"},
      {"url":"?variant=99","price":800,"priceCurrency":"JPY"}]}</script>
      <script>window.ShopifyAnalytics.meta.currency = 'JPY';
      var meta = {"product":{"handle":"kii-ab","variants":[{"id":11,"public_title":"200g","price":176000},{"id":22,"public_title":"500g","price":352000}]}};
      </script>
    ''',
        nomad,
        spanish: true,
      );
      expect(product.offers.map((b) => (b.grams, b.price)), [
        (200, 1760),
        (500, 3520),
        (null, 800),
      ]);
    },
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';

RoasterProduct _read(String body) => parseRoasterProduct(
  '<meta property="og:type" content="product"><main><h1>La Roma</h1>$body</main>',
  Uri.https('example.org', '/products/la-roma'),
  spanish: true,
);

void main() {
  test('reads paired divs, including collapsed specifications', () {
    final product = _read('''
      <section hidden="until-found">
        <div><div>NOTAS DE CATA</div><div>Caramelo, Almendras y Panela</div></div>
        <div><div>Variedad</div><div>Caturra</div></div>
      </section>
      <product-recommendations><div><div>Variedad</div><div>Geisha</div></div></product-recommendations>
      <footer><p>Notas de cata: limón</p></footer>''');
    expect(product.bean.flavorNotes, ['Caramelo', 'Almendras', 'Panela']);
    expect(product.bean.origins.single.variety, 'Caturra');
  });

  test('recognizes product tasting lists and deduplicates mobile copies', () {
    final product = _read(
      '''
      <p>Apple | Pear | Fig</p>
      <div class="product-details"><rte-formatter><p>Cranberries | Red Fruits | Grapes</p></rte-formatter></div>
      <div class="product-description"><p>Cranberries | Red Fruits | Grapes</p></div>
      <div class="related"><div class="product-description"><p>Melon · Chocolate</p></div></div>''',
    );
    expect(product.bean.flavorNotes, ['Cranberries', 'Red Fruits', 'Grapes']);
    expect(product.description, isNot(contains('Melon')));
  });

  test('leaves conflicting lists, navigation and flavor scores empty', () {
    for (final body in [
      '<div class="product-description"><p>Chocolate · Miel</p><p>Pera · Lima</p></div>',
      '<p class="product-description">Notas de envío y entrega.</p>',
      '<dl><dt>Sabor</dt><dd>8.5 sobre 10</dd></dl>',
      '<div class="product-description"><p>Espresso | Filtro | Suscripción</p></div>',
      '<div><div>Notas de cata</div><div><a href="/shop">Ver ficha</a></div></div>',
    ]) {
      expect(_read(body).bean.flavorNotes, isEmpty, reason: body);
    }
  });

  test('uses the roaster’s words and keeps the finish out of the notes', () {
    final product = _read(
      '''
      <script type="application/ld+json">{"@type":"Product","name":"La Roma",
        "description":"Un café con notas a ciruela, avellanas &amp;amp; chocolate negro, con una acidez suave."}</script>''',
    );
    expect(product.bean.flavorNotes, [
      'ciruela',
      'avellanas',
      'chocolate negro',
    ]);
  });

  test('keeps neighboring facts out of a tasting phrase', () {
    final product = _read('''<div class="product-description">
      <p>Tastes like cacao and lime</p><p>Process: Washed</p></div>''');
    expect(product.bean.flavorNotes, ['cacao', 'lime']);
  });

  test('supplements Nano evidence with copy from the current product', () {
    final product = _read(
      '''
      <div class="product-details"><rte-formatter><p>Cultivado por Ana en Huila.</p></rte-formatter></div>
      <product-recommendations><div class="product-description"><p>Cultivado por Luis en Tolima.</p></div></product-recommendations>''',
    );
    expect(nanoPrompt(product), contains('Cultivado por Ana en Huila.'));
    expect(product.description, isNot(contains('Luis')));
    expect(product.bean.origins, isEmpty);
  });
}

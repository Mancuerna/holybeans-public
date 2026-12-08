import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/bean_exchange.dart';
import 'package:holybeans/domain/nano_import.dart';
import 'package:holybeans/domain/roaster_product.dart';

void main() {
  const product = RoasterProduct(
    SharedBean(
      name: 'A',
      roaster: 'B',
      origins: [SharedOrigin(country: 'Kenya', altitudeMeters: 1700)],
    ),
    [(grams: 250.0, price: 18.0, currency: 'EUR')],
    null,
    description: 'Cultivado por María. Proceso lavado.',
  );
  test('only adds supported empty fields with literal evidence', () {
    final facts = nanoFacts(product, '''{
      "producer":{"value":"María","quote":"Cultivado por María."},
      "country":{"value":"María","quote":"Cultivado por María."},
      "variety":{"value":"Proceso","quote":"Proceso lavado."},
      "priceCents":{"value":"lavado","quote":"Proceso lavado."},
      "process":{"value":"natural","quote":"Proceso natural."}
    }''');
    expect(facts.keys, ['producer']);
    final result = applyNanoFacts(product, facts);
    expect(result.bean.origins.single.toJson(), {
      'country': 'Kenya',
      'producer': 'María',
      'altitudeMeters': 1700,
    });
    expect(result.offers, same(product.offers));
    expect(result.forBag(result.offers.single).priceCents, 1800);
    expect(nanoFacts(product, 'invalid'), isEmpty);
  });
  test('skips missing source and protects ambiguous origins', () {
    const blend = RoasterProduct(
      SharedBean(name: 'Blend', roaster: 'B'),
      [],
      null,
      multipleOrigins: true,
    );
    expect(missingNanoFields(blend), ['tastingNotes']);
    expect(nanoPrompt(blend), isNull);
  });
}

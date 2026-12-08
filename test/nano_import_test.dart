import 'dart:convert';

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
  test(
    'reviews cited notes individually and preserves their source and order',
    () {
      const evidence = 'Cacao, miel; fruta roja. Café decaf.';
      final result = inspectNanoFacts(
        ['tastingNotes'],
        evidence,
        '''{
      "tastingNotes": [
        {"value":"Cacao, miel","quote":"Cacao, miel; fruta roja."},
        {"value":"fruta roja","quote":"fruta roja."},
        {"value":"fruta roja","quote":"fruta roja."},
        {"value":"kiwi","quote":"kiwi fresco"},
        {"value":"decaf","quote":"decaf"},
        "cacao"
      ]
    }''',
      );
      final notes = result.accepted['tastingNotes']!;
      expect(notes.toJson()['items'], [
        {'value': 'Cacao, miel', 'quote': 'Cacao, miel; fruta roja.'},
        {'value': 'fruta roja', 'quote': 'fruta roja.'},
      ]);
      expect(result.rejected.values.map((r) => r['reason']), [
        'duplicate',
        'quote_absent_from_source',
        'decaf_as_tasting_note',
        'expected_value_and_quote',
      ]);
      expect(applyNanoFacts(product, result.accepted).bean.flavorNotes, [
        'Cacao, miel',
        'fruta roja',
      ]);
    },
  );

  test('processing terms with literal evidence cannot fill harvest', () {
    for (final term in ['lavado', 'Natural', 'washed', 'fully washed']) {
      final fact = {'value': term, 'quote': term};
      final result = inspectNanoFacts(
        ['harvest', 'process'],
        term,
        jsonEncode({'harvest': fact, 'process': fact}),
      );
      expect(result.rejected['harvest']?['reason'], 'process_as_harvest');
      expect(result.accepted['process']?.value, term);
    }
    final result = inspectNanoFacts(
      ['harvest'],
      'Cosecha 2025/26',
      '{"harvest":{"value":"2025/26","quote":"Cosecha 2025/26"}}',
    );
    expect(result.accepted['harvest']?.value, '2025/26');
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

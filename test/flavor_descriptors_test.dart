import 'package:flutter_test/flutter_test.dart';
import 'package:holybeans/domain/flavor_descriptors.dart';
import 'package:holybeans/domain/text_suggestions.dart';

void main() {
  test('recognition is exact, bilingual and accent/case insensitive', () {
    for (final name in ['peach', ' MELOCOTÓN ', 'durazno', 'melocoton']) {
      expect(recognizeFlavorNote(name), FlavorDescriptor.peach);
    }
    expect(recognizeFlavorNote('JAZMI\u0301N'), FlavorDescriptor.jasmine);
    expect(
      recognizeFlavorNote('dark chocolate'),
      FlavorDescriptor.darkChocolate,
    );
    expect(recognizeFlavorNote('chocolate'), FlavorDescriptor.chocolate);
    expect(recognizeFlavorNote('nueces'), FlavorDescriptor.walnut);
    expect(recognizeFlavorNote('frutos secos'), FlavorDescriptor.nutty);
    expect(recognizeFlavorNote('lemon cake'), isNull);
    expect(recognizeFlavorNote('chocolate y naranja'), isNull);
    expect(recognizeFlavorNote('un recuerdo de mi infancia'), isNull);
  });

  test('aliases cannot collide with another descriptor', () {
    final owner = <String, FlavorDescriptor>{};
    for (final descriptor in FlavorDescriptor.values) {
      for (final alias in descriptor.aliases) {
        final folded = foldSuggestion(alias);
        expect(owner[folded] ?? descriptor, descriptor, reason: alias);
        owner[folded] = descriptor;
      }
    }
  });

  test('new aliases deduplicate without rewriting imported notes', () {
    const existing = ['Peach', 'JASMINE', 'tarta de la abuela'];
    expect(appendFlavorNote(existing, 'melocotón'), existing);
    expect(appendFlavorNote(existing, 'Jazmín'), existing);
    expect(appendFlavorNote(existing, ' TARTA DE LA ABUELA '), existing);
    expect(appendFlavorNote(existing, '  cacao '), [...existing, 'cacao']);
    expect(appendFlavorNote(existing, ''), existing);
    expect(existing, ['Peach', 'JASMINE', 'tarta de la abuela']);
  });

  test('suggestions accept either language and skip selected aliases', () {
    expect(suggestFlavorNotes('dur', []), [FlavorDescriptor.peach]);
    expect(suggestFlavorNotes(' MELOCO ', []), [FlavorDescriptor.peach]);
    expect(suggestFlavorNotes('dur', ['peach']), isEmpty);
    expect(suggestFlavorNotes('', []), isEmpty);
    expect(suggestFlavorNotes('lemon cake', []), isEmpty);
    expect(
      suggestFlavorNotes('chocolate', []),
      contains(FlavorDescriptor.chocolate),
    );
    expect(
      suggestFlavorNotes('chocolate', []),
      contains(FlavorDescriptor.darkChocolate),
    );
  });

  test('flavour groups specify sensory families independently of colour', () {
    expect(FlavorDescriptor.peach.group, FlavorDescriptor.apricot.group);
    expect(FlavorDescriptor.jasmine.group, FlavorGroup.blossom);
    expect(FlavorDescriptor.rose.group, FlavorGroup.petals);
    expect(FlavorDescriptor.lavender.group.family, FlavorFamily.floral);
    expect(FlavorDescriptor.blueberry.group, FlavorGroup.darkFruit);
    expect(FlavorDescriptor.cocoa.group, FlavorGroup.chocolate);
    expect(FlavorDescriptor.hazelnut.group, FlavorGroup.nuts);
    expect(FlavorDescriptor.cinnamon.group, FlavorGroup.spices);
    expect(
      FlavorDescriptor.values.map((d) => d.group).toSet(),
      FlavorGroup.values.toSet(),
    );
  });

  test('leading list connectors are cleaned without splitting a phrase', () {
    expect(cleanFlavorNote(' Y   TARTA DE LA ABUELA '), 'tarta de la abuela');
    expect(cleanFlavorNote('And Chocolate y naranja'), 'chocolate y naranja');
    expect(cleanFlavorNote('Yuzu'), 'yuzu');
    expect(recognizeFlavorNote('Earl Grey'), FlavorDescriptor.bergamotTea);
    expect(recognizeFlavorNote('e HIGOS'), FlavorDescriptor.fig);
    expect(recognizeFlavorNote('y Melocoton'), FlavorDescriptor.peach);
    expect(appendFlavorNote(['Peach'], 'y Melocotón'), ['Peach']);
    expect(appendFlavorNote(['Y MELocotón'], 'peach'), ['Y MELocotón']);
    expect(appendFlavorNote([], 'And Toffee'), ['toffee']);
  });

  test('bilingual names cover general and specific tasting terms', () {
    expect(
      recognizeFlavorNote('frutos rojos'),
      recognizeFlavorNote('red berries'),
    );
    expect(
      recognizeFlavorNote('frutas del bosque'),
      FlavorDescriptor.forestFruits,
    );
    expect(
      recognizeFlavorNote('fruta tropical'),
      FlavorDescriptor.tropicalFruit,
    );
    expect(recognizeFlavorNote('azucar de caña'), FlavorDescriptor.caneSugar);
    expect(recognizeFlavorNote('CrAnBeRrIeS'), FlavorDescriptor.cranberry);
  });

  test('free-text notes take the colour of a descriptor they name', () {
    expect(flavorNoteGroup('peach'), FlavorGroup.stoneFruit);
    expect(flavorNoteGroup('Cherry jam'), FlavorGroup.redFruit);
    expect(flavorNoteGroup('flowers'), FlavorGroup.blossom);
    expect(flavorNoteGroup('Stewed strawberries'), FlavorGroup.redFruit);
    expect(flavorNoteGroup('brown sugar notes'), FlavorGroup.sugar);
    expect(flavorNoteGroup('cacao.'), FlavorGroup.chocolate);
    expect(flavorNoteGroup('suave té de jazmín'), FlavorGroup.tea);
    expect(flavorNoteGroup('tea-like'), isNull);
    // Identity stays exact: the colour does not make it a descriptor.
    expect(recognizeFlavorNote('Cherry jam'), isNull);
  });
}

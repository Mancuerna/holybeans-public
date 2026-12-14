import 'package:holybeans/domain/text_suggestions.dart';

/// Sensory categories are independent of the UI palette.
enum FlavorFamily {
  fruit,
  floral,
  sweet,
  nuttyCocoa,
  spicy,
  vegetal,
  fermented,
  roasted,
}

enum FlavorGroup {
  redFruit(FlavorFamily.fruit),
  darkFruit(FlavorFamily.fruit),
  orchard(FlavorFamily.fruit),
  stoneFruit(FlavorFamily.fruit),
  driedFruit(FlavorFamily.fruit),
  citrus(FlavorFamily.fruit),
  zesty(FlavorFamily.fruit),
  tropical(FlavorFamily.fruit),
  blossom(FlavorFamily.floral),
  petals(FlavorFamily.floral),
  sugar(FlavorFamily.sweet),
  chocolate(FlavorFamily.nuttyCocoa),
  nuts(FlavorFamily.nuttyCocoa),
  spices(FlavorFamily.spicy),
  tea(FlavorFamily.vegetal),
  herbs(FlavorFamily.vegetal),
  fermentation(FlavorFamily.fermented),
  roast(FlavorFamily.roasted);

  const FlavorGroup(this.family);
  final FlavorFamily family;
}

/// Exact bilingual aliases. Display labels live in the app localizations.
enum FlavorDescriptor {
  strawberry(FlavorGroup.redFruit, [
    'strawberry',
    'fresa',
    'frutilla',
    'strawberries',
    'fresas',
    'frutillas',
  ]),
  raspberry(FlavorGroup.redFruit, [
    'raspberry',
    'frambuesa',
    'raspberries',
    'frambuesas',
  ]),
  redcurrant(FlavorGroup.redFruit, [
    'redcurrant',
    'grosella roja',
    'red currant',
  ]),
  cherry(FlavorGroup.redFruit, ['cherry', 'cereza', 'cherries', 'cerezas']),
  pomegranate(FlavorGroup.redFruit, ['pomegranate', 'granada']),
  redFruits(FlavorGroup.redFruit, [
    'red fruits',
    'frutos rojos',
    'red fruit',
    'red berries',
    'frutas rojas',
    'fruta roja',
    'fruto rojo',
  ]),
  cranberry(FlavorGroup.redFruit, [
    'cranberry',
    'arándano rojo',
    'cranberries',
    'arándanos rojos',
  ]),
  sourCherry(FlavorGroup.redFruit, ['sour cherry', 'guinda', 'cereza ácida']),
  watermelon(FlavorGroup.redFruit, ['watermelon', 'sandía']),
  blackberry(FlavorGroup.darkFruit, [
    'blackberry',
    'mora',
    'zarzamora',
    'blackberries',
    'moras',
  ]),
  blueberry(FlavorGroup.darkFruit, [
    'blueberry',
    'arándano',
    'arándano azul',
    'blueberries',
    'arándanos',
    'arándanos azules',
  ]),
  blackcurrant(FlavorGroup.darkFruit, [
    'blackcurrant',
    'grosella negra',
    'black currant',
    'cassis',
  ]),
  grape(FlavorGroup.darkFruit, ['grape', 'uva', 'grapes', 'uvas']),
  forestFruits(FlavorGroup.darkFruit, [
    'forest fruits',
    'frutas del bosque',
    'frutos del bosque',
    'forest berries',
    'wild berries',
    'bayas silvestres',
    'frutillas del bosque',
  ]),
  darkFruits(FlavorGroup.darkFruit, [
    'dark fruits',
    'frutos negros',
    'black fruits',
    'dark berries',
    'frutas negras',
  ]),
  berries(FlavorGroup.darkFruit, ['berries', 'bayas', 'berry', 'baya']),
  blackGrape(FlavorGroup.darkFruit, [
    'black grape',
    'uva negra',
    'red grape',
    'uva tinta',
  ]),
  apple(FlavorGroup.orchard, ['apple', 'manzana', 'manzanas', 'apples']),
  pear(FlavorGroup.orchard, ['pear', 'pera', 'peras', 'pears']),
  redApple(FlavorGroup.orchard, ['red apple', 'manzana roja']),
  greenApple(FlavorGroup.orchard, [
    'green apple',
    'manzana verde',
    'granny smith',
  ]),
  quince(FlavorGroup.orchard, ['quince', 'membrillo']),
  whiteGrape(FlavorGroup.orchard, [
    'white grape',
    'uva blanca',
    'green grape',
    'uva verde',
  ]),
  peach(FlavorGroup.stoneFruit, [
    'peach',
    'melocotón',
    'durazno',
    'peaches',
    'melocotones',
    'duraznos',
  ]),
  apricot(FlavorGroup.stoneFruit, [
    'apricot',
    'albaricoque',
    'damasco',
    'apricots',
    'albaricoques',
  ]),
  nectarine(FlavorGroup.stoneFruit, ['nectarine', 'nectarina']),
  plum(FlavorGroup.stoneFruit, ['plum', 'ciruela', 'plums', 'ciruelas']),
  stoneFruit(FlavorGroup.stoneFruit, [
    'stone fruit',
    'fruta de hueso',
    'frutas de hueso',
    'stone fruits',
    'fruta de carozo',
  ]),
  yellowPlum(FlavorGroup.stoneFruit, ['yellow plum', 'ciruela amarilla']),
  raisin(FlavorGroup.driedFruit, ['raisin', 'pasa', 'pasas']),
  prune(FlavorGroup.driedFruit, ['prune', 'ciruela pasa']),
  fig(FlavorGroup.driedFruit, ['fig', 'higo', 'figs', 'higos']),
  date(FlavorGroup.driedFruit, ['date', 'dátil', 'dates', 'dátiles']),
  driedFruits(FlavorGroup.driedFruit, [
    'dried fruit',
    'fruta deshidratada',
    'dried fruits',
    'frutas deshidratadas',
    'fruta desecada',
  ]),
  driedApricot(FlavorGroup.driedFruit, ['dried apricot', 'orejón', 'orejones']),
  orange(FlavorGroup.citrus, ['orange', 'naranja', 'oranges', 'naranjas']),
  mandarin(FlavorGroup.citrus, [
    'mandarin',
    'mandarina',
    'mandarin orange',
    'tangerine',
  ]),
  lemon(FlavorGroup.citrus, ['lemon', 'limón', 'lemons', 'limones']),
  grapefruit(FlavorGroup.citrus, ['grapefruit', 'pomelo', 'toronja']),
  bergamot(FlavorGroup.citrus, ['bergamot', 'bergamota']),
  citrus(FlavorGroup.citrus, [
    'citrus',
    'cítricos',
    'citrus fruit',
    'cítrico',
    'citrus fruits',
    'notas cítricas',
  ]),
  orangePeel(FlavorGroup.citrus, [
    'orange peel',
    'piel de naranja',
    'cáscara de naranja',
    'orange zest',
    'ralladura de naranja',
  ]),
  bloodOrange(FlavorGroup.citrus, ['blood orange', 'naranja sanguina']),
  clementine(FlavorGroup.citrus, ['clementine', 'clementina']),
  lemonPeel(FlavorGroup.citrus, [
    'lemon peel',
    'piel de limón',
    'lemon zest',
    'ralladura de limón',
    'cáscara de limón',
  ]),
  lime(FlavorGroup.zesty, ['lime', 'lima']),
  yuzu(FlavorGroup.zesty, ['yuzu']),
  limeZest(FlavorGroup.zesty, [
    'lime zest',
    'ralladura de lima',
    'lime peel',
    'piel de lima',
  ]),
  mango(FlavorGroup.tropical, ['mango']),
  pineapple(FlavorGroup.tropical, ['pineapple', 'piña', 'ananás']),
  papaya(FlavorGroup.tropical, ['papaya']),
  passionFruit(FlavorGroup.tropical, [
    'passion fruit',
    'fruta de la pasión',
    'maracuyá',
    'parchita',
    'passionfruit',
    'fruta de pasión',
  ]),
  banana(FlavorGroup.tropical, ['banana', 'plátano']),
  coconut(FlavorGroup.tropical, ['coconut', 'coco']),
  lychee(FlavorGroup.tropical, ['lychee', 'lichi', 'litchi']),
  guava(FlavorGroup.tropical, ['guava', 'guayaba']),
  tropicalFruit(FlavorGroup.tropical, [
    'tropical fruit',
    'fruta tropical',
    'frutas tropicales',
    'tropical fruits',
  ]),
  melon(FlavorGroup.tropical, ['melon', 'melón']),
  kiwi(FlavorGroup.tropical, ['kiwi']),
  tamarind(FlavorGroup.tropical, ['tamarind', 'tamarindo']),
  starFruit(FlavorGroup.tropical, ['star fruit', 'carambola', 'starfruit']),
  dragonFruit(FlavorGroup.tropical, [
    'dragon fruit',
    'pitahaya',
    'pitaya',
    'dragonfruit',
  ]),
  soursop(FlavorGroup.tropical, ['soursop', 'guanábana']),
  granadilla(FlavorGroup.tropical, ['sweet granadilla', 'granadilla']),
  floral(FlavorGroup.blossom, [
    'floral',
    'flores',
    'flower',
    'flor',
    'florales',
    'flowers',
  ]),
  jasmine(FlavorGroup.blossom, ['jasmine', 'jazmín']),
  orangeBlossom(FlavorGroup.blossom, [
    'orange blossom',
    'azahar',
    'flor de azahar',
    'flor de naranjo',
    'orange flower',
  ]),
  lavender(FlavorGroup.blossom, ['lavender', 'lavanda']),
  whiteFlowers(FlavorGroup.blossom, [
    'white flowers',
    'flores blancas',
    'white flower',
    'flor blanca',
    'white florals',
  ]),
  elderflower(FlavorGroup.blossom, ['elderflower', 'flor de saúco', 'saúco']),
  honeysuckle(FlavorGroup.blossom, ['honeysuckle', 'madreselva']),
  magnolia(FlavorGroup.blossom, ['magnolia']),
  rose(FlavorGroup.petals, ['rose', 'rosa', 'roses', 'rosas']),
  hibiscus(FlavorGroup.petals, ['hibiscus', 'hibisco', 'flor de jamaica']),
  violet(FlavorGroup.petals, ['violet', 'violeta', 'violets', 'violetas']),
  roseWater(FlavorGroup.petals, ['rose water', 'agua de rosas', 'rosewater']),
  caramel(FlavorGroup.sugar, ['caramel', 'caramelo']),
  honey(FlavorGroup.sugar, ['honey', 'miel']),
  brownSugar(FlavorGroup.sugar, [
    'brown sugar',
    'azúcar moreno',
    'azúcar morena',
  ]),
  molasses(FlavorGroup.sugar, ['molasses', 'melaza']),
  mapleSyrup(FlavorGroup.sugar, [
    'maple syrup',
    'sirope de arce',
    'jarabe de arce',
  ]),
  vanilla(FlavorGroup.sugar, ['vanilla', 'vainilla']),
  panela(FlavorGroup.sugar, ['panela', 'unrefined cane sugar']),
  caneSugar(FlavorGroup.sugar, ['cane sugar', 'azúcar de caña']),
  sugarCane(FlavorGroup.sugar, ['sugar cane', 'caña de azúcar', 'sugarcane']),
  toffee(FlavorGroup.sugar, ['toffee', 'tofi']),
  nougat(FlavorGroup.sugar, ['nougat', 'turrón']),
  syrup(FlavorGroup.sugar, ['syrup', 'sirope', 'jarabe']),
  butterscotch(FlavorGroup.sugar, ['butterscotch', 'caramelo de mantequilla']),
  dulceDeLeche(FlavorGroup.sugar, ['dulce de leche', 'arequipe']),
  jam(FlavorGroup.sugar, ['jam', 'mermelada']),
  cottonCandy(FlavorGroup.sugar, [
    'cotton candy',
    'algodón de azúcar',
    'candy floss',
  ]),
  marzipan(FlavorGroup.sugar, ['marzipan', 'mazapán']),
  biscuit(FlavorGroup.sugar, [
    'biscuit',
    'galleta',
    'cookie',
    'cookies',
    'galletas',
  ]),
  chocolate(FlavorGroup.chocolate, ['chocolate']),
  darkChocolate(FlavorGroup.chocolate, [
    'dark chocolate',
    'chocolate negro',
    'chocolate amargo',
    'bittersweet chocolate',
    'chocolate oscuro',
  ]),
  milkChocolate(FlavorGroup.chocolate, [
    'milk chocolate',
    'chocolate con leche',
  ]),
  cocoa(FlavorGroup.chocolate, [
    'cocoa',
    'cacao',
    'cocoa powder',
    'cacao en polvo',
  ]),
  whiteChocolate(FlavorGroup.chocolate, [
    'white chocolate',
    'chocolate blanco',
  ]),
  cocoaNib(FlavorGroup.chocolate, [
    'cocoa nibs',
    'nibs de cacao',
    'cacao nibs',
  ]),
  chocolateTruffle(FlavorGroup.chocolate, [
    'chocolate truffle',
    'trufa de chocolate',
  ]),
  almond(FlavorGroup.nuts, ['almond', 'almendra', 'almonds', 'almendras']),
  hazelnut(FlavorGroup.nuts, [
    'hazelnut',
    'avellana',
    'hazelnuts',
    'avellanas',
  ]),
  walnut(FlavorGroup.nuts, ['walnut', 'nuez', 'nueces', 'walnuts']),
  peanut(FlavorGroup.nuts, ['peanut', 'cacahuete', 'maní', 'peanuts']),
  nutty(FlavorGroup.nuts, ['nutty', 'frutos secos', 'nuts', 'fruto seco']),
  pistachio(FlavorGroup.nuts, [
    'pistachio',
    'pistacho',
    'pistachios',
    'pistachos',
  ]),
  pecan(FlavorGroup.nuts, ['pecan', 'nuez pecana', 'pecans', 'pecana']),
  cashew(FlavorGroup.nuts, [
    'cashew',
    'anacardo',
    'cashews',
    'anacardos',
    'marañón',
  ]),
  macadamia(FlavorGroup.nuts, [
    'macadamia',
    'macadamia nut',
    'nuez de macadamia',
  ]),
  praline(FlavorGroup.nuts, ['praline', 'praliné']),
  cinnamon(FlavorGroup.spices, ['cinnamon', 'canela']),
  clove(FlavorGroup.spices, ['clove', 'clavo']),
  nutmeg(FlavorGroup.spices, ['nutmeg', 'nuez moscada']),
  anise(FlavorGroup.spices, ['anise', 'anís']),
  pepper(FlavorGroup.spices, ['pepper', 'pimienta']),
  cardamom(FlavorGroup.spices, ['cardamom', 'cardamomo']),
  ginger(FlavorGroup.spices, ['ginger', 'jengibre']),
  licorice(FlavorGroup.spices, ['licorice', 'regaliz', 'liquorice']),
  spices(FlavorGroup.spices, [
    'spices',
    'especias',
    'spice',
    'spicy',
    'especiado',
    'especiada',
  ]),
  blackPepper(FlavorGroup.spices, ['black pepper', 'pimienta negra']),
  blackTea(FlavorGroup.tea, ['black tea', 'té negro']),
  greenTea(FlavorGroup.tea, ['green tea', 'té verde']),
  chamomile(FlavorGroup.tea, ['chamomile', 'manzanilla', 'camomile']),
  whiteTea(FlavorGroup.tea, ['white tea', 'té blanco']),
  bergamotTea(FlavorGroup.tea, ['earl grey', 'té earl grey', 'earl grey tea']),
  jasmineTea(FlavorGroup.tea, ['jasmine tea', 'té de jazmín', 'té jazmín']),
  oolong(FlavorGroup.tea, ['oolong', 'té oolong', 'oolong tea']),
  matcha(FlavorGroup.tea, ['matcha', 'té matcha', 'matcha tea']),
  herbal(FlavorGroup.herbs, [
    'herbal',
    'hierbas',
    'herb-like',
    'herbs',
    'herbáceo',
    'herbácea',
  ]),
  mint(FlavorGroup.herbs, [
    'mint',
    'menta',
    'peppermint',
    'spearmint',
    'hierbabuena',
  ]),
  rosemary(FlavorGroup.herbs, ['rosemary', 'romero']),
  lemongrass(FlavorGroup.herbs, [
    'lemongrass',
    'hierba limón',
    'lemon grass',
    'zacate limón',
    'limoncillo',
  ]),
  eucalyptus(FlavorGroup.herbs, ['eucalyptus', 'eucalipto']),
  freshGrass(FlavorGroup.herbs, [
    'fresh grass',
    'hierba fresca',
    'cut grass',
    'césped recién cortado',
  ]),
  fermented(FlavorGroup.fermentation, [
    'fermented',
    'fermentado',
    'fermentada',
  ]),
  winey(FlavorGroup.fermentation, ['winey', 'vinoso', 'wine', 'vino']),
  rum(FlavorGroup.fermentation, ['rum', 'ron']),
  liqueur(FlavorGroup.fermentation, ['liqueur', 'licor', 'liquor', 'licoroso']),
  redWine(FlavorGroup.fermentation, ['red wine', 'vino tinto']),
  whiteWine(FlavorGroup.fermentation, ['white wine', 'vino blanco']),
  whisky(FlavorGroup.fermentation, ['whisky', 'whiskey']),
  woody(FlavorGroup.roast, ['woody', 'madera', 'amaderado', 'amaderada']),
  tobacco(FlavorGroup.roast, ['tobacco', 'tabaco']),
  smoky(FlavorGroup.roast, ['smoky', 'ahumado', 'smoke', 'ahumada', 'humo']),
  toastedBread(FlavorGroup.roast, ['toast', 'pan tostado', 'toasted bread']),
  cedar(FlavorGroup.roast, ['cedar', 'cedro', 'cedar wood']),
  cereal(FlavorGroup.roast, ['cereal', 'cereales', 'grains']),
  malt(FlavorGroup.roast, ['malt', 'malta', 'malty', 'malteado']);

  const FlavorDescriptor(this.group, this.aliases);
  final FlavorGroup group;
  final List<String> aliases;
}

final _descriptorsByAlias = {
  for (final descriptor in FlavorDescriptor.values)
    for (final alias in descriptor.aliases) foldSuggestion(alias): descriptor,
};

final _leadingConnector = RegExp(
  r'^(?:(?:y|e|and|&)\s+)+',
  caseSensitive: false,
);
final _spaces = RegExp(r'\s+');
final _words = RegExp(r'[\s\-/.;:()]+');

/// Normalizes labels and new editor entries without mutating imported profiles.
/// Only strip a list connector at the beginning, never inside a personal note.
String cleanFlavorNote(String note) {
  final text = note
      .trim()
      .replaceFirst(_leadingConnector, '')
      .replaceAll(_spaces, ' ');
  if (text.isEmpty) return '';
  if (text == text.toUpperCase()) return text.toLowerCase();
  return text[0].toLowerCase() + text.substring(1);
}

String _key(String note) =>
    foldSuggestion(note.trim().replaceFirst(_leadingConnector, ''));

/// Recognizes whole notes only. A pastry with lemon remains free text.
FlavorDescriptor? recognizeFlavorNote(String note) =>
    _descriptorsByAlias[_key(note)];

final _maxWords = _descriptorsByAlias.keys
    .map((alias) => alias.split(' ').length)
    .reduce((a, b) => a > b ? a : b);

/// Use the most specific phrase for colour, keeping the original identity.
FlavorGroup? flavorNoteGroup(String note) {
  final key = _key(note);
  if (_descriptorsByAlias[key] case final descriptor?) return descriptor.group;
  final words = key.split(_words).where((w) => w.isNotEmpty).toList();
  FlavorDescriptor? find(String text) =>
      _descriptorsByAlias[text] ??
      (text.endsWith('ies')
          ? _descriptorsByAlias['${text.substring(0, text.length - 3)}y']
          : null) ??
      (text.endsWith('es')
          ? _descriptorsByAlias[text.substring(0, text.length - 2)]
          : null) ??
      (text.endsWith('s')
          ? _descriptorsByAlias[text.substring(0, text.length - 1)]
          : null);
  for (var size = _maxWords; size > 0; size--) {
    for (var i = 0; i + size <= words.length; i++) {
      if (find(words.sublist(i, i + size).join(' ')) case final found?) {
        return found.group;
      }
    }
  }
  return null;
}

List<String> splitFlavorNotes(String source) => [
  for (final part in source.split(','))
    if (part.trim().isNotEmpty) part.trim(),
];

/// Extra terms for the lazy search index, independent of the current locale.
String flavorSearchAliases(String? profile) {
  if (profile == null) return '';
  return splitFlavorNotes(profile)
      .map(recognizeFlavorNote)
      .nonNulls
      .toSet()
      .expand((descriptor) => descriptor.aliases)
      .join(' ');
}

Object _identity(String note) {
  final key = _key(note);
  return _descriptorsByAlias[key] ?? key;
}

/// Adds a new note without rewriting existing notes, including imported aliases.
List<String> appendFlavorNote(List<String> notes, String note) {
  final cleaned = cleanFlavorNote(note);
  final id = _identity(cleaned);
  if (cleaned.isEmpty || notes.any((existing) => _identity(existing) == id)) {
    return List.of(notes);
  }
  return [...notes, cleaned];
}

/// Prefer visible prefixes before applying the limit, retaining bilingual input.
List<FlavorDescriptor> suggestFlavorNotes(
  String query,
  List<String> selected, {
  String Function(FlavorDescriptor)? label,
}) {
  final folded = _key(query);
  if (folded.isEmpty) return const [];
  final used = selected.map(recognizeFlavorNote).toSet();
  final matches = <FlavorDescriptor, String>{};
  for (final entry in _descriptorsByAlias.entries) {
    final descriptor = entry.value;
    if (!used.contains(descriptor) && entry.key.startsWith(folded)) {
      matches.putIfAbsent(
        descriptor,
        () =>
            foldSuggestion(label?.call(descriptor) ?? descriptor.aliases.first),
      );
    }
  }
  int rank(String name) => name == folded
      ? 0
      : name.startsWith(folded)
      ? 1
      : 2;
  final sorted = matches.keys.toList()
    ..sort((a, b) {
      final first = matches[a]!;
      final second = matches[b]!;
      final priority = rank(first).compareTo(rank(second));
      return priority == 0 ? first.compareTo(second) : priority;
    });
  return sorted.take(5).toList();
}

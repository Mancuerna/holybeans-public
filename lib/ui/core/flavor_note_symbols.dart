import 'package:holybeans/domain/flavor_descriptors.dart';

/// Match a whole descriptor (including its bilingual aliases). A custom
/// phrase can inherit a family colour without acquiring a misleading symbol.
String? flavorNoteSymbol(String note) => switch (recognizeFlavorNote(note)) {
  FlavorDescriptor.strawberry => '🍓',
  FlavorDescriptor.blueberry => '🫐',
  FlavorDescriptor.cherry || FlavorDescriptor.sourCherry => '🍒',
  FlavorDescriptor.apple || FlavorDescriptor.redApple => '🍎',
  FlavorDescriptor.greenApple => '🍏',
  FlavorDescriptor.pear => '🍐',
  FlavorDescriptor.peach => '🍑',
  FlavorDescriptor.grape ||
  FlavorDescriptor.blackGrape ||
  FlavorDescriptor.whiteGrape => '🍇',
  FlavorDescriptor.watermelon => '🍉',
  FlavorDescriptor.melon => '🍈',
  FlavorDescriptor.orange ||
  FlavorDescriptor.mandarin ||
  FlavorDescriptor.bloodOrange ||
  FlavorDescriptor.clementine ||
  FlavorDescriptor.orangePeel => '🍊',
  FlavorDescriptor.lemon ||
  FlavorDescriptor.lime ||
  FlavorDescriptor.lemonPeel ||
  FlavorDescriptor.limeZest => '🍋',
  FlavorDescriptor.mango => '🥭',
  FlavorDescriptor.pineapple => '🍍',
  FlavorDescriptor.kiwi => '🥝',
  FlavorDescriptor.banana => '🍌',
  FlavorDescriptor.coconut => '🥥',
  FlavorDescriptor.jasmine || FlavorDescriptor.chamomile => '🌼',
  FlavorDescriptor.rose || FlavorDescriptor.roseWater => '🌹',
  FlavorDescriptor.orangeBlossom || FlavorDescriptor.magnolia => '🌸',
  FlavorDescriptor.hibiscus => '🌺',
  FlavorDescriptor.honey => '🍯',
  FlavorDescriptor.mapleSyrup => '🍁',
  FlavorDescriptor.caramel ||
  FlavorDescriptor.toffee ||
  FlavorDescriptor.butterscotch => '🍬',
  FlavorDescriptor.biscuit => '🍪',
  FlavorDescriptor.chocolate ||
  FlavorDescriptor.darkChocolate ||
  FlavorDescriptor.milkChocolate ||
  FlavorDescriptor.whiteChocolate ||
  FlavorDescriptor.chocolateTruffle ||
  FlavorDescriptor.cocoa ||
  FlavorDescriptor.cocoaNib => '🍫',
  FlavorDescriptor.hazelnut => '🌰',
  FlavorDescriptor.peanut => '🥜',
  FlavorDescriptor.ginger => '🫚',
  FlavorDescriptor.blackTea ||
  FlavorDescriptor.greenTea ||
  FlavorDescriptor.whiteTea ||
  FlavorDescriptor.bergamotTea ||
  FlavorDescriptor.jasmineTea ||
  FlavorDescriptor.oolong ||
  FlavorDescriptor.matcha => '🍵',
  FlavorDescriptor.mint || FlavorDescriptor.rosemary => '🌿',
  FlavorDescriptor.redWine || FlavorDescriptor.whiteWine => '🍷',
  FlavorDescriptor.whisky || FlavorDescriptor.rum => '🥃',
  FlavorDescriptor.toastedBread => '🍞',
  FlavorDescriptor.cereal || FlavorDescriptor.malt => '🌾',
  _ => null,
};

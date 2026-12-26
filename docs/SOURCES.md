# Sources and credits

HolyBeans has its own interface, data model and explanatory text. These sources
inform its calculations and integrations; their names do not imply endorsement.

## Coffee and water

- [Robert Asami’s Watering Hole recipe collection](https://www.robertasami.com/water)
- [Coffee Ad Astra: Water for Coffee Extraction](https://coffeeadastra.com/2018/12/16/water-for-coffee-extraction/)
- [Barista Hustle: DIY Water Recipes Redux](https://www.baristahustle.com/diy-water-recipes-redux/)
- [Espresso Aficionados: Water](https://espressoaf.com/guides/water.html)
- [Lotus Water instructions](https://lotuscoffeeproducts.com/pages/product-instructions)
- [GWO brewing](https://gwo.coffee/pages/brewing)
- [SCA sample preparation, SCA-102-2024](https://sca.coffee/s/AW_SCA-102_Sample-Preparation_281024_Secured.pdf)
- [Barista Hustle cupping protocol](https://www.baristahustle.com/wp-content/uploads/2024/01/Barista-Hustle-Cupping-Protocols-10_01_2024.pdf)
- [World Coffee Research sensory lexicon](https://worldcoffeeresearch.org/resources/sensory-lexicon)
- [Research on espresso brewing ratios and sensory properties](https://doi.org/10.1111/1750-3841.16531)

Cupping tools are for personal notes; they are not a certification or an official
professional scoring system. Water presets retain their source links in the app.

## Caffeine estimates

The model in `lib/domain/caffeine.dart` estimates milligrams per gram of dry
coffee delivered to the cup. Multiply by dose and personal share. The following
rounded scenarios are HolyBeans assumptions. The endpoints illustrate recipe
and bean variability and carry no statistical coverage guarantee.

| Method | Low | Central | High |
| --- | ---: | ---: | ---: |
| Espresso 1∶1 | 4 | 6 | 8 |
| Espresso 1∶2 | 6 | 8 | 10 |
| Espresso 1∶3 | 7 | 9.5 | 12 |
| Filter | 3 | 9 | 12 |
| Cold brew | 6 | 9 | 12 |
| Immersion | 5 | 8 | 11 |
| AeroPress | 6 | 8 | 11 |
| Moka | 5 | 8 | 12 |
| Other | 3 | 8 | 12 |
| Decaf, any method | 0.1 | 0.3 | 1 |

- [Schmieder et al., 2023, table 2](https://doi.org/10.3390/foods12152871)
  informs the increase in espresso caffeine with beverage weight. Interpolate
  between ratios, clamp beyond them and assume 1∶2 when output is missing.
  [James Hoffmann’s measurements](https://www.youtube.com/watch?v=etnMr8oUSDo)
  put an 18 g double near 110 mg and a pour-over near 170 mg. Both fit the
  scenarios above. His [café comparison](https://www.youtube.com/watch?v=_HvsxuM7ljs)
  illustrates why a drink name alone is insufficient.
- [Angeloni et al., 2019](https://www.sciencedirect.com/science/article/pii/S0963996918308093)
  and [Molecules, 2026](https://doi.org/10.3390/molecules31122163)
  compare methods. Concentration alone can reverse a ranking per gram. The
  model uses broad groups and skips adjustments for grind, roast and time.
- [Molecules, 2025, figure 4](https://doi.org/10.3390/molecules30204080)
  reports about 1.7 times as much caffeine in robusta as arabica for V60.
  We approximate this multiplier across methods for the robusta fraction
  of regular coffee. Unknown regular coffee defaults to arabica. The decaf
  scenario gives about 5 mg for 18 g, consistent with the typical serving
  range in the [FDA overview](https://www.fda.gov/consumers/consumer-updates/spilling-beans-how-much-caffeine-too-much).
- The projection sums each recorded intake over the last 48 hours times
  `0.5 ^ (elapsed hours / 4)`, assuming immediate absorption and no more
  drinks. The [EFSA overview](https://www.efsa.europa.eu/sites/default/files/corporate_publications/files/efsaexplainscaffeine150527.pdf)
  gives a typical four-hour half-life and a range of two to eight hours
  for healthy adults. The shaded band uses the same central doses with
  two- and eight-hour half-lives. It illustrates the effect of elimination
  time alone and carries no probability or personal prediction. During a
  simulation the future band includes the extra cup.
  The projection cannot determine blood levels or a safe dose.

## Devices and resources

- [NiimBlueLib](https://github.com/MultiMote/niimbluelib): community Niimbot protocol;
  [MIT notice](../assets/licenses/niimbluelib.txt).
- [Marklife L11 wire protocol](https://thermal-label.github.io/marklife/protocol/l11):
  independent P12/P15 encoders.
- [Fichero 5836 wire reference](https://github.com/0xMH/fichero-printer/blob/main/docs/PROTOCOL.md):
  independent AiYin D11s encoder and acknowledgement/error handling.
- Typonos PM240: independent TSPL encoder derived from the Labelnize 4.10.0
  device profile and command path.
  No Labelnize binaries or proprietary source code are included.
- [Meticulous integration](https://github.com/cjborchert/ha-meticulous) and
  [cards](https://github.com/cjborchert/ha-meticulous-cards):
  [MIT notices](../assets/licenses/meticulous-piston.txt).
- [Acaia SDK for Android](https://github.com/acaia/AcaiaSDK) ([notice and Apache 2.0 license](../assets/licenses/acaia-sdk.txt)).
- Acaia physical button reference: [aioacaia MIT notice](../assets/licenses/aioacaia.txt).
- [Gaggimate](https://github.com/jniebuhr/gaggimate): documented history format and read-only endpoints.
- The Alba brewing and cupping sounds (`alba_*.wav`) were created for HolyBeans
  with OpenAI Sound. The completion cue uses the full three-note motif.
  Shorter cues use edited, retuned notes from the same recording.
- The Brazil origin sound (`brazil_faaah.mp3`) was supplied by a contributor.
- IBM Plex: [font license](../assets/fonts/OFL.txt).
- Noto Emoji: [font license](../assets/licenses/noto-emoji.txt).
- Café catalogue source: [Coffee & Translation map](https://coffeeandtranslation.com/pages/mapa-cafe-especialidad).
  Municipality enrichment uses [geoBoundaries](https://www.geoboundaries.org/)
  and [Portugal DGT CAOP](https://www.dgterritorio.gov.pt/atividades/cartografia/cartografia-tematica/caop).

The offline café catalogue contains venue names, categories and coordinates
from the public map retrieved on 16 December 2026. It contains no reviews,
descriptions or photographs. Source URLs and municipality metadata are retained
in the JSON and the source is credited in the app. Spanish municipality enrichment
uses geoBoundaries gbOpen ESP ADM3 (IGN/Open Data ESRI, CC BY 4.0); Portuguese
municipality enrichment uses DGT CAOP2025 with source attribution. No boundary
geometries are bundled. The application's code license does not relicense
third-party source material.

[BeanConqueror](https://github.com/graphefruit/Beanconqueror) and
[BeanStats](https://beanstats.com/) inspired workflow ideas. The Beanstats importer follows the
[backup format](https://www.beanstats.com/docs/features/import/) and
[export units](https://www.beanstats.com/docs/features/export/).

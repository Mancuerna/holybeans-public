import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_ratio.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

/// Recorded fields in reading order. Count each hidden parameter only once.
class BrewDetailFields {
  BrewDetailFields({
    required AppLocalizations strings,
    required Brew brew,
    required BrewMethod? method,
    required BrewPours pours,
    required List<String> tools,
    required List<String> photoFiles,
    required Set<BrewParameter> hidden,
    required bool reveal,
    required double? cost,
  }) {
    final s = strings;
    final locale = regionalLocale.toString();
    String number(double value, [String pattern = '0.#']) =>
        formatDecimal(value, pattern: pattern, locale: locale);
    T? read<T>(BrewParameter key, T? value) {
      if (value != null && hidden.contains(key)) {
        _hidden.add(key);
        if (!reveal) return null;
      }
      return value;
    }

    espresso = isEspressoMethod(
      category: method?.category,
      methodName: method?.name ?? brew.methodName,
    );
    rating = read(BrewParameter.rating, brew.rating);
    final water = read(BrewParameter.water, brew.waterGrams);
    final beverage = read(BrewParameter.beverage, brew.beverageGrams);
    final ratio = read(
      BrewParameter.ratio,
      formatBrewRatio(
        methodCategory: method?.category,
        methodName: method?.name ?? brew.methodName,
        doseGrams: brew.doseGrams,
        waterGrams: brew.waterGrams,
        beverageGrams: brew.beverageGrams,
        localeName: locale,
      ),
    );
    String? trimmed(String? value) =>
        value == null || value.trim().isEmpty ? null : value.trim();
    tds = read(BrewParameter.tds, brew.tdsPercent);
    ey = read(BrewParameter.ey, brewExtractionYield(brew));
    final bypass = read(BrewParameter.bypass, brew.bypassGrams);
    final cup = afterBypass(
      beverageGrams: brew.beverageGrams,
      bypassGrams: bypass,
      tdsPercent: tds,
    );
    stats = [
      if (brew.doseGrams case final dose?)
        StatItem(s.dose, formatGrams(dose, locale)),
      if (!brew.isPreGround)
        if (read(BrewParameter.grindSetting, trimmed(brew.grindSetting))
            case final setting?)
          StatItem(s.grindSetting, setting),
      if (!espresso && water != null)
        StatItem(s.water, formatGrams(water, locale)),
      if (beverage != null)
        StatItem(s.brewOutput, formatGrams(beverage, locale)),
      if (ratio != null) StatItem(s.ratio, ratio),
      if (brew.timeSeconds case final seconds?)
        StatItem(s.timeShort, formatDuration(seconds)),
      if (read(BrewParameter.temperature, brew.temperatureC) case final temp?)
        StatItem(s.temperature, '${number(temp)} °C'),
      if (read(BrewParameter.pressure, brew.pressureBar) case final bar?)
        StatItem(s.pressure, '${number(bar)} bar'),
      if (read(BrewParameter.preinfusion, brew.preinfusionSeconds)
          case final pre?)
        StatItem(s.preinfusion, '$pre s'),
      if (read(BrewParameter.firstDrip, brew.firstDripSeconds) case final drip?)
        StatItem(s.firstDrip, '$drip s'),
      if (espresso && water != null)
        StatItem(s.water, formatGrams(water, locale)),
      if (read(BrewParameter.bloom, brew.bloomSeconds) case final duration?)
        StatItem(s.bloomTime, '$duration s'),
      if (read(BrewParameter.bloomCount, pours.bloomCount) case final blooms?)
        StatItem(s.bloomCount, '$blooms'),
      if (read(BrewParameter.pourCount, pours.pourCount) case final count?)
        StatItem(s.pourCount, '$count'),
      if (read(BrewParameter.tds, brew.brix) case final bx?)
        StatItem(s.brix, '$bx °Bx · × ${brew.brixFactor}'),
      if (tds case final tds?)
        StatItem(
          brew.brix != null ? s.estimatedTds : s.tds,
          '${number(tds, '0.##')} %',
        ),
      if (bypass != null) StatItem(s.bypassWater, formatGrams(bypass, locale)),
      if (cup != null && beverage != null)
        StatItem(s.inCup, formatGrams(cup.grams, locale)),
      if (cup?.tdsPercent case final finalTds?)
        StatItem(s.finalTds, '≈ ${number(finalTds, '0.00')} %'),
      if (ey case final ey?)
        StatItem(
          brew.brix != null ? '${s.ey} ≈' : s.ey,
          '${number(ey, '0.0')} %',
        ),
      if (brew.consumedPercent case final share?)
        StatItem(s.caffeineShare, '$share%'),
      if (read(BrewParameter.cost, cost) case final amount?)
        StatItem(s.brewCost, formatEuro(amount, locale)),
    ];

    final grinderName = brew.isPreGround
        ? s.preGround
        : trimmed(brew.grinderName);
    final grinder = [
      ?read(BrewParameter.grinder, grinderName),
      if (!brew.isPreGround) ...[
        if (read(BrewParameter.grindRpm, brew.grindRpm) case final rpm?)
          '$rpm RPM',
        if (read(BrewParameter.feederRpm, brew.feederRpm) case final rpm?)
          '${s.feederRpm}: $rpm',
      ],
    ];
    equipment = [
      if (grinder.isNotEmpty) DetailRow.compact(s.grinder, grinder.join(', ')),
      if (read(BrewParameter.profile, trimmed(brew.profileName))
          case final profile?)
        DetailRow.compact(s.profileName, profile),
      if (brew.recipientName != null &&
          brew.recipientGrams != null &&
          (brew.recipientIsPortafilter ||
              read(BrewParameter.beverage, brew.recipientName) != null))
        DetailRow.compact(
          brew.recipientIsPortafilter ? s.portafilter : s.recipient,
          '${brew.recipientName} · ${number(brew.recipientGrams!)} g',
        ),
      if (read(BrewParameter.waterProfile, trimmed(brew.waterProfileName))
          case final profile?)
        DetailRow.compact(s.waterProfile, profile),
      if (tools.isNotEmpty && read(BrewParameter.tools, tools) != null)
        DetailRow.compact(s.methodTools, tools.join(', ')),
    ];

    showPhases =
        pours.phases.isNotEmpty &&
        read(BrewParameter.pourDetails, pours.phases) != null;

    notes = read(BrewParameter.notes, trimmed(brew.notes));
    photos = read(BrewParameter.photos, photoFiles.isEmpty ? null : photoFiles);
  }

  final _hidden = <BrewParameter>{};
  int get hiddenCount => _hidden.length;
  late final bool espresso;
  late final double? rating;
  late final List<StatItem> stats;
  late final List<DetailRow> equipment;
  late final bool showPhases;
  late final double? tds;
  late final double? ey;
  late final String? notes;
  late final List<String>? photos;
}

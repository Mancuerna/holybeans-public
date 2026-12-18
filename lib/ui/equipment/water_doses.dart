import 'package:flutter/material.dart';
import 'package:holybeans/data/preferences/water_stock_settings.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_stock.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:holybeans/ui/equipment/water_stocks.dart';
import 'package:holybeans/ui/equipment/water_warning.dart';

/// Switch the measuring method without changing the saved dry recipe.
class WaterDoses extends StatefulWidget {
  const WaterDoses({
    super.key,
    required this.recipe,
    required this.litres,
    this.checklist = false,
    this.settings,
  });
  final WaterRecipe recipe;
  final double litres;
  final bool checklist;
  final WaterStockSettings? settings;

  @override
  State<WaterDoses> createState() => _WaterDosesState();
}

class _WaterDosesState extends State<WaterDoses> {
  final weighed = <WaterSalt>{};
  bool useStocks = false;
  late final settings = widget.settings == null
      ? WaterStockSettings.open()
      : Future.value(widget.settings!);
  late final bottles = settings.then((store) => store.load());

  @override
  void didUpdateWidget(WaterDoses oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.litres != oldWidget.litres ||
        widget.recipe != oldWidget.recipe) {
      weighed.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    if (widget.recipe.grams.values.every((g) => g <= 1e-8)) {
      return Text(s.waterNoDose);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          children: [
            for (final stocks in [false, true])
              ChoiceChip(
                key: ValueKey(stocks ? 'water-use-stocks' : 'water-use-dry'),
                label: Text(stocks ? s.waterStocks : s.waterStockDirect),
                selected: useStocks == stocks,
                onSelected: (_) {
                  if (useStocks != stocks) {
                    setState(() {
                      useStocks = stocks;
                      weighed.clear();
                    });
                  }
                },
              ),
          ],
        ),
        if (useStocks)
          FutureBuilder<Map<StockKey, WaterStock>>(
            future: bottles,
            builder: (context, snapshot) {
              if (snapshot.hasError) return WaterWarning(s.dataError);
              final stocks = snapshot.data;
              if (stocks == null) return const LinearProgressIndicator();
              return _list(context, stocks);
            },
          )
        else
          _list(context, {}),
      ],
    );
  }

  Widget _list(BuildContext context, Map<StockKey, WaterStock> stocks) {
    final s = AppLocalizations.of(context);
    final recipe = widget.recipe;
    final dry = {
      for (final e in recipe.grams.entries)
        if (e.value > 1e-8)
          stockKey(e.key, recipe.calcium):
              e.value * widget.litres / recipe.litres,
    };
    final measured = {
      for (final e in dry.entries)
        if (stocks[e.key] case final bottle?) e.key: bottle.dose(e.value),
    };
    final ml = measured.entries
        .where((e) => stocks[e.key]!.unit == StockUnit.millilitres)
        .fold<double>(0, (sum, e) => sum + e.value);
    final overflow = ml > widget.litres * 1000 + 1e-8;
    final anyWeight = measured.keys.any(
      (key) => stocks[key]!.unit == StockUnit.grams,
    );
    final tiny = dry.entries.any((e) => (measured[e.key] ?? e.value) < .01);
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (tiny) WaterWarning(s.waterStockTiny),
        if (useStocks) ...[
          if (overflow)
            WaterWarning(s.waterStockOverflow)
          else ...[
            Text(s.waterStockFinish, style: small),
            if (anyWeight) Text(s.waterStockWeighed, style: small),
          ],
          if (measured.length < dry.length)
            Text(s.waterStockMissing, style: small),
        ] else if (!widget.checklist)
          Text(s.waterDirectHint, style: small),
        for (final e in dry.entries)
          Builder(
            builder: (context) {
              final key = e.key;
              final salt = key.salt;
              final stock = stocks[key];
              final dose = measured[key];
              final amount = stock == null || dose == null
                  ? formatWaterDose(e.value)
                  : '${dose < .001 ? '< ${fieldNumber(.001)}' : fieldNumber(dose)} ${stockUnit(stock.unit)}';
              final detail = [
                saltFormula(salt, key.calcium),
                if (stock != null) ...[
                  '${s.waterStockEquivalent} · ${formatWaterDose(e.value)}',
                  if (dose! > stock.total) s.waterStockMore,
                ] else if (useStocks)
                  s.waterStockDry,
              ].join(' · ');
              final title = saltLabel(s, salt);
              final stackDose =
                  MediaQuery.sizeOf(context).width /
                          MediaQuery.textScalerOf(context).scale(1) <
                      300 ||
                  amount.length > 12;
              final doseLabel = Text(
                amount,
                key: ValueKey('water-dose-${salt.name}'),
                style: Theme.of(context).textTheme.titleMedium,
              );
              final line = widget.checklist
                  ? CheckboxListTile(
                      key: ValueKey('water-weigh-${salt.name}'),
                      contentPadding: EdgeInsets.zero,
                      title: Text('$amount · $title'),
                      subtitle: Text(detail),
                      value: weighed.contains(salt),
                      onChanged: overflow
                          ? null
                          : (checked) => setState(() {
                              if (checked == true) {
                                weighed.add(salt);
                              } else {
                                weighed.remove(salt);
                              }
                            }),
                    )
                  : ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: stackDose
                          ? Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [Text(title), doseLabel],
                            )
                          : Text(title),
                      subtitle: Text(detail),
                      trailing: stackDose ? null : doseLabel,
                    );
              if (!useStocks) return line;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  line,
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      key: ValueKey('stock-edit-${salt.name}'),
                      icon: Icon(
                        stock == null ? Icons.add : Icons.edit_outlined,
                      ),
                      label: Text(
                        stock == null ? s.waterStockAdd : stockLabel(stock),
                      ),
                      onPressed: () async {
                        final store = await settings;
                        if (!context.mounted) return;
                        final updated = await editStock(
                          context,
                          store,
                          stocks,
                          key,
                        );
                        if (updated != null && mounted) {
                          setState(() {
                            stocks
                              ..clear()
                              ..addAll(updated);
                            weighed.clear();
                          });
                        }
                      },
                    ),
                  ),
                ],
              );
            },
          ),
        if (widget.checklist && !useStocks) Text(s.waterReady),
      ],
    );
  }
}

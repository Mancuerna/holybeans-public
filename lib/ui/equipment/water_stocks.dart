import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/preferences/water_stock_settings.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_stock.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/equipment/water_calculator_fields.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';
import 'package:holybeans/ui/equipment/water_warning.dart';

String stockUnit(StockUnit unit) => unit == StockUnit.grams ? 'g' : 'mL';

String stockLabel(WaterStock stock) =>
    '${fieldExact(stock.saltGrams)} g / ${fieldExact(stock.total)} ${stockUnit(stock.unit)}';

class WaterStocksPage extends StatefulWidget {
  const WaterStocksPage({super.key, this.settings});
  final WaterStockSettings? settings;

  @override
  State<WaterStocksPage> createState() => _WaterStocksPageState();
}

class _WaterStocksPageState extends State<WaterStocksPage> {
  late final settings = widget.settings == null
      ? WaterStockSettings.open()
      : Future.value(widget.settings!);
  late final bottles = settings.then((store) => store.load());

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.waterStocks)),
      body: FutureBuilder<Map<StockKey, WaterStock>>(
        future: bottles,
        builder: (context, snapshot) {
          if (snapshot.hasError) return Center(child: Text(s.dataError));
          final stocks = snapshot.data;
          if (stocks == null) {
            return const Center(child: CircularProgressIndicator());
          }
          final keys = [
            for (final salt in WaterSalt.values) ...[
              stockKey(salt, CalciumForm.dihydrate),
              if (salt == WaterSalt.calciumChloride)
                stockKey(salt, CalciumForm.anhydrous),
            ],
          ];
          return SafeArea(
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text(s.waterStockGuide),
                const SizedBox(height: 12),
                for (final key in keys)
                  Card(
                    child: ListTile(
                      key: ValueKey(
                        'stock-${key.salt.name}-${key.calcium.name}',
                      ),
                      title: Text(saltLabel(s, key.salt)),
                      subtitle: Text(
                        [
                          saltFormula(key.salt, key.calcium),
                          if (stocks[key] case final stock?) stockLabel(stock),
                        ].join(' · '),
                      ),
                      trailing: Icon(
                        stocks.containsKey(key)
                            ? Icons.edit_outlined
                            : Icons.add,
                      ),
                      onTap: () async {
                        final store = await settings;
                        if (!context.mounted) return;
                        final updated = await editStock(
                          context,
                          store,
                          stocks,
                          key,
                        );
                        if (updated != null && mounted) {
                          setState(
                            () => stocks
                              ..clear()
                              ..addAll(updated),
                          );
                        }
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

Future<Map<StockKey, WaterStock>?> editStock(
  BuildContext context,
  WaterStockSettings settings,
  Map<StockKey, WaterStock> stocks,
  StockKey bottle,
) => showModalBottomSheet<Map<StockKey, WaterStock>>(
  context: context,
  useSafeArea: true,
  showDragHandle: true,
  isScrollControlled: true,
  builder: (_) =>
      _StockEditor(settings: settings, stocks: stocks, bottle: bottle),
);

class _StockEditor extends StatefulWidget {
  const _StockEditor({
    required this.settings,
    required this.stocks,
    required this.bottle,
  });
  final WaterStockSettings settings;
  final Map<StockKey, WaterStock> stocks;
  final StockKey bottle;
  @override
  State<_StockEditor> createState() => _StockEditorState();
}

class _StockEditorState extends State<_StockEditor> {
  late final current = widget.stocks[widget.bottle];
  late StockUnit unit = current?.unit ?? StockUnit.grams;
  late final salt = TextEditingController(text: fieldExact(current?.saltGrams));
  late final total = TextEditingController(
    text: fieldExact(current?.total ?? 100),
  );
  final form = GlobalKey<FormState>();
  bool busy = false;
  String? error;

  @override
  void dispose() {
    salt.dispose();
    total.dispose();
    super.dispose();
  }

  Future<void> _submit({bool remove = false}) async {
    final s = AppLocalizations.of(context);
    final updated = {...widget.stocks};
    if (remove) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(s.waterStockRemove),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(s.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(s.delete),
            ),
          ],
        ),
      );
      if (!mounted || confirm != true) return;
      updated.remove(widget.bottle);
    } else {
      if (!form.currentState!.validate()) return;
      try {
        updated[widget.bottle] = WaterStock(
          key: widget.bottle,
          unit: unit,
          saltGrams: parseNumber(salt.text)!,
          total: parseNumber(total.text)!,
        );
      } on FormatException {
        setState(() => error = s.waterStockInvalid);
        return;
      }
    }
    setState(() => busy = true);
    try {
      await widget.settings.save(updated.values);
      if (mounted) Navigator.pop(context, updated);
    } catch (e, stack) {
      reportError(e, stack);
      if (mounted) {
        setState(() {
          busy = false;
          error = s.saveFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final key = widget.bottle;
    return SafeArea(
      child: Form(
        key: form,
        child: ListView(
          shrinkWrap: true,
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            20 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          children: [
            Text(
              saltLabel(s, key.salt),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            Text(saltFormula(key.salt, key.calcium)),
            const SizedBox(height: 12),
            Text(s.waterStockHint),
            if (key.salt == WaterSalt.gypsum) WaterWarning(s.waterStockGypsum),
            if (key.salt == WaterSalt.calciumCarbonate)
              WaterWarning(s.waterStockCarbonate),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final value in StockUnit.values)
                  ChoiceChip(
                    key: ValueKey('stock-unit-${value.name}'),
                    label: Text(
                      value == StockUnit.grams
                          ? s.waterStockMass
                          : s.waterStockVolume,
                    ),
                    selected: value == unit,
                    onSelected: busy
                        ? null
                        : (_) => setState(() => unit = value),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            waterInput(
              salt,
              s.waterStockSalt,
              s,
              key: 'stock-salt',
              positive: true,
            ),
            const SizedBox(height: 16),
            waterInput(
              total,
              unit == StockUnit.grams
                  ? s.waterStockTotalMass
                  : s.waterStockTotalVolume,
              s,
              key: 'stock-total',
              positive: true,
              maximum: 100000,
            ),
            if (error case final message?) WaterWarning(message),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('stock-save'),
              onPressed: busy ? null : _submit,
              child: Text(s.save),
            ),
            if (current != null)
              TextButton(
                onPressed: busy ? null : () => _submit(remove: true),
                child: Text(s.delete),
              ),
          ],
        ),
      ),
    );
  }
}

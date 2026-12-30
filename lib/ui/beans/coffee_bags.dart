import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/domain/freshness.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/beans/freeze_reminder_field.dart';
import 'package:holybeans/ui/beans/freezer_widgets.dart';
import 'package:holybeans/ui/beans/open_cupping_message.dart';
import 'package:holybeans/ui/beans/share_bean_sheet.dart';
import 'package:holybeans/ui/beans/stock_adjustment_form.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:uuid/uuid.dart';

class CoffeeBags extends StatelessWidget {
  const CoffeeBags({
    super.key,
    required this.coffee,
    required this.lots,
    required this.portions,
    required this.refresh,
    required this.actions,
  });
  final Coffee coffee;
  final List<CoffeeLot> lots;
  final List<FrozenPortion> portions;
  final Future<void> Function() refresh;
  final JournalActions actions;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final locale = regionalLocale.toString();
    final historical = lots.where((lot) => lot.separatePurchase != true).length;
    final active = coffee.archivedAtMs == null;
    final frozenByLot = <String, double>{};
    for (final p in portions) {
      frozenByLot.update(
        p.lotId,
        (g) => g + p.remainingGrams,
        ifAbsent: () => p.remainingGrams,
      );
    }
    int? paid(CoffeeLot lot) => lot.separatePurchase == true
        ? lot.purchasePriceCents
        : historical == 1
        ? lot.purchasePriceCents ?? coffee.paidPriceCents
        : null;
    Future<void> edit(CoffeeLot lot) async {
      await showDialog<void>(
        context: context,
        builder: (_) => _BagEditor(
          coffee: coffee,
          previous: lot,
          suggestedGrams: lots.firstOrNull?.initialGrams,
          price: paid(lot),
          editPrice: lot.separatePurchase == true || historical == 1,
          actions: actions,
        ),
      );
      if (context.mounted) await refresh();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Text(s.coffeeBags, style: Theme.of(context).textTheme.titleLarge),
        if (historical > 1 && coffee.paidPriceCents != null)
          Text(
            '${s.historicalPurchase} ${formatEuro(coffee.paidPriceCents! / 100, locale)}',
          ),
        for (final lot in lots)
          ListTile(
            contentPadding: EdgeInsets.zero,
            key: ValueKey('coffee-bag-${lot.id}'),
            dense: true,
            title: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              children: [
                Text('${s.bag} ${bagCode(lot.id)}'),
                Text(
                  [
                    if (lot.archivedAtMs != null) s.archivedStatus,
                    if (frozenByLot[lot.id] case final frozen? when frozen > 0)
                      '${s.frozen} ${formatGrams(frozen, locale)}',
                    if (lot.remainingGrams case final g?)
                      formatGrams(g, locale)
                    else
                      s.unknownStock,
                  ].join(' · '),
                ),
              ],
            ),
            subtitle: _bagDates(s, lot, paid(lot)),
            onTap: active && lot.archivedAtMs == null ? () => edit(lot) : null,
            trailing: active && lot.archivedAtMs == null
                ? PopupMenuButton<String>(
                    tooltip: s.bag,
                    itemBuilder: (_) => [
                      PopupMenuItem(value: 'share', child: Text(s.share)),
                      if (lot.separatePurchase == true)
                        PopupMenuItem(value: 'delete', child: Text(s.delete)),
                      if (lot.remainingGrams == null || lot.remainingGrams! > 0)
                        PopupMenuItem(value: 'brew', child: Text(s.actionBrew)),
                      PopupMenuItem(
                        value: 'adjust',
                        child: Text(s.stockAdjustTitle),
                      ),
                      if ((lot.remainingGrams ?? 0) > 0)
                        PopupMenuItem(
                          value: 'freeze',
                          child: Text(s.freezeCoffee),
                        ),
                    ],
                    onSelected: (action) async {
                      switch (action) {
                        case 'delete':
                          final confirmed = await showDialog<bool>(
                            context: context,
                            builder: (dialog) => AlertDialog(
                              title: Text(s.delete),
                              content: Text(
                                '${s.deleteBagMessage}\n${bagLabel(lot, s)}',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dialog, false),
                                  child: Text(s.cancel),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(dialog, true),
                                  child: Text(s.delete),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            try {
                              await actions.commands.mutations.deleteUnusedBag(
                                lot,
                              );
                            } on OpenCuppingException catch (error) {
                              if (context.mounted) {
                                actions.navigation.message(
                                  openCuppingMessage(context, error),
                                );
                              }
                            } catch (e) {
                              if (context.mounted) {
                                showOperationError(context, e, s.bagInUse);
                              }
                            }
                          }
                        case 'share':
                          await showBeanTransferSheet(
                            context,
                            actions.read,
                            coffee,
                            bag: lot,
                          );
                        case 'brew':
                          await actions.navigation.openBrewForm(
                            [coffee],
                            initialCoffeeId: coffee.id,
                            initialLotId: lot.id,
                          );
                        case 'adjust':
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => StockAdjustmentForm(
                                repository: actions.commands.stockEdits,
                                coffee: coffee,
                                stock: CoffeeStock(
                                  lots: [lot],
                                  portions: portions,
                                ),
                              ),
                            ),
                          );
                        case 'freeze':
                          final labels = await showFreezeSheet(
                            context,
                            actions.commands.freezer,
                            lots: [lot],
                          );
                          if (labels != null && labels.isNotEmpty) {
                            actions.navigation.message(
                              labels.length == 1
                                  ? s.frozenSaved(labels.single)
                                  : s.frozenBatchSaved(labels.length),
                            );
                          }
                      }
                    },
                  )
                : null,
          ),
      ],
    );
  }
}

Widget? _bagDates(AppLocalizations s, CoffeeLot lot, int? price) {
  final roast = DateTime.tryParse(lot.roastDate ?? '');
  final purchase = DateTime.tryParse(lot.purchaseDate ?? '');
  final locale = regionalLocale;
  final lines = [
    if (roast != null)
      [
        '${s.labelRoastGroup} ${formatRegionalDate(roast, locale)}',
        if (daysSinceRoast(roast, DateTime.now()) case final days?)
          days == 0 ? s.today : s.daysAgo(days),
      ].join(' · '),
    if (purchase != null || price != null)
      [
        if (purchase != null)
          '${s.coffeePurchase} ${formatRegionalDate(purchase, locale)}',
        if (price != null) formatEuro(price / 100, locale.toString()),
      ].join(' · '),
  ];
  return lines.isEmpty ? null : Text(lines.join('\n'));
}

Future<void> showPurchaseEditor(
  BuildContext context,
  JournalActions actions,
  Coffee coffee, {
  double? suggestedGrams,
  int? suggestedPrice,
  String? suggestedRoastDate,
}) => showDialog<void>(
  context: context,
  builder: (_) => _BagEditor(
    coffee: coffee,
    previous: null,
    suggestedGrams: suggestedGrams,
    price: suggestedPrice,
    initialRoast: suggestedRoastDate,
    editPrice: true,
    actions: actions,
  ),
);

class _BagEditor extends StatefulWidget {
  const _BagEditor({
    required this.coffee,
    required this.previous,
    required this.suggestedGrams,
    required this.price,
    required this.editPrice,
    this.initialRoast,
    required this.actions,
  });
  final Coffee coffee;
  final CoffeeLot? previous;
  final double? suggestedGrams;
  final int? price;
  final bool editPrice;
  final String? initialRoast;
  final JournalActions actions;
  @override
  State<_BagEditor> createState() => _BagEditorState();
}

class _BagEditorState extends State<_BagEditor> {
  late final grams = TextEditingController(
    text:
        (widget.previous == null
                ? widget.suggestedGrams
                : widget.previous?.initialGrams)
            ?.toString() ??
        '',
  );
  late final price = TextEditingController(
    text: widget.price == null ? '' : (widget.price! / 100).toStringAsFixed(2),
  );
  late DateTime? roast = DateTime.tryParse(
    widget.previous?.roastDate ?? widget.initialRoast ?? '',
  );
  late DateTime? purchase = widget.previous == null
      ? DateTime.now()
      : DateTime.tryParse(widget.previous!.purchaseDate ?? '');
  final requestId = const Uuid().v4();
  final freezeGrams = TextEditingController();
  bool freeze = false;
  late bool remind = widget.previous?.freezeReminder == true;
  final form = GlobalKey<FormState>();
  bool busy = false;
  String? error;
  @override
  void dispose() {
    grams.dispose();
    price.dispose();
    freezeGrams.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await widget.actions.commands.mutations.saveBag(
        widget.coffee.id,
        previous: widget.previous,
        roastDate: roast == null ? null : formatIsoCalendarDate(roast!),
        purchaseDate: purchase == null
            ? null
            : formatIsoCalendarDate(purchase!),
        grams: parseNumber(grams.text),
        priceCents: parsePriceCents(price.text),
        requestId: requestId,
        freezeReminder: remind,
        freezeGrams: freeze ? parseNumber(freezeGrams.text) : null,
        frozenDate: freeze ? formatIsoCalendarDate(DateTime.now()) : null,
        reactivate: widget.coffee.archivedAtMs != null,
      );
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          error = journalWriteErrorText(
            context,
            e,
            AppLocalizations.of(context).saveFailed,
          );
          busy = false;
        });
      }
    }
  }

  Widget dateField(
    String label,
    DateTime? date,
    ValueChanged<DateTime?> update,
  ) => ListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(label),
    subtitle: date == null
        ? null
        : Text(formatRegionalDate(date, regionalLocale)),
    trailing: date == null
        ? const Icon(Icons.calendar_today_outlined)
        : IconButton(
            icon: const Icon(Icons.clear),
            onPressed: busy ? null : () => setState(() => update(null)),
          ),
    onTap: busy
        ? null
        : () async {
            final picked = await showDatePicker(
              locale: regionalLocale,
              context: context,
              initialDate: date ?? DateTime.now(),
              firstDate: DateTime(1900),
              lastDate: DateTime(2200),
            );
            if (mounted && picked != null) setState(() => update(picked));
          },
  );

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return PopScope(
      canPop: !busy,
      child: AlertDialog(
        title: Text(widget.previous == null ? s.addBag : s.editBag),
        content: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.coffee.archivedAtMs != null)
                  Text(s.bagReactivatesCoffee),
                dateField(s.roastDate, roast, (d) => roast = d),
                FreezeReminderField(
                  roast: roast,
                  days: widget.coffee.restDays,
                  enabled: remind,
                  pauseDays: widget.previous?.frozenPauseDays ?? 0,
                  onChanged: busy ? null : (v) => setState(() => remind = v),
                ),
                dateField(s.bagPurchaseDate, purchase, (d) => purchase = d),
                TextFormField(
                  controller: grams,
                  decoration: InputDecoration(labelText: s.purchasedQuantity),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (v) =>
                      (v ?? '').trim().isEmpty || (parseNumber(v!) ?? 0) > 0
                      ? null
                      : s.invalidNumber,
                ),
                if (widget.editPrice)
                  TextFormField(
                    controller: price,
                    decoration: InputDecoration(labelText: s.paidPrice),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (v) =>
                        (v ?? '').trim().isEmpty || parsePriceCents(v!) != null
                        ? null
                        : s.invalidPrice,
                  ),
                if (widget.previous == null)
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.freezeCoffee),
                    value: freeze,
                    onChanged: busy
                        ? null
                        : (v) => setState(() {
                            freeze = v;
                            if (v && freezeGrams.text.isEmpty) {
                              freezeGrams.text = grams.text;
                            }
                          }),
                  ),
                if (freeze)
                  TextFormField(
                    controller: freezeGrams,
                    decoration: InputDecoration(labelText: s.frozen),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    validator: (v) {
                      final value = parseNumber(v ?? '');
                      return value == null ||
                              value <= 0 ||
                              value > (parseNumber(grams.text) ?? 0)
                          ? s.invalidNumber
                          : null;
                    },
                  ),
                if (error != null) Text(error!),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: busy ? null : () => Navigator.pop(context),
            child: Text(s.cancel),
          ),
          FilledButton(onPressed: busy ? null : save, child: Text(s.save)),
        ],
      ),
    );
  }
}

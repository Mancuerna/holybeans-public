import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/coffee_freshness.dart';
import 'package:holybeans/data/repositories/journal_data.dart';
import 'package:holybeans/data/repositories/stock.dart';
import 'package:holybeans/domain/coffee_freshness.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/beans/freshness_widgets.dart';

typedef FreshnessRequest = ({
  Coffee coffee,
  List<CoffeeLot> lots,
  List<CoffeeLot> allLots,
  List<Coffee> coffees,
  List<Brew> brews,
  List<CoffeeComponent> components,
  List<BrewMethod> methods,
  int? frozenAge,
  DateTime now,
});
CoffeeFreshness? _prepare(FreshnessRequest request) => coffeeFreshness(
  coffee: request.coffee,
  lots: request.lots,
  coffees: request.coffees,
  brews: request.brews,
  allLots: request.allLots,
  components: request.components,
  methods: request.methods,
  frozenOnlyAge: request.frozenAge,
  now: request.now,
);

/// Rated history is requested only for this detail, without notes or pours.
class LiveFreshnessSection extends StatefulWidget {
  const LiveFreshnessSection({
    super.key,
    required this.data,
    required this.coffee,
    required this.lots,
    required this.allLots,
    required this.methods,
    required this.frozenAge,
    this.now,
    this.portions = const [],
  });
  final JournalData data;
  final Coffee coffee;
  final List<CoffeeLot> lots;
  final List<CoffeeLot> allLots;
  final List<BrewMethod> methods;
  final int? frozenAge;
  final DateTime? now;
  final List<FrozenPortion> portions;
  @override
  State<LiveFreshnessSection> createState() => _LiveFreshnessSectionState();
}

class _LiveFreshnessSectionState extends State<LiveFreshnessSection> {
  String? selectedBagId;
  late final stream = widget.data.reads?.watchAnalytics(ratedOnly: true);
  @override
  Widget build(BuildContext context) => StreamBuilder<List<Brew>>(
    stream: stream,
    initialData: stream == null ? widget.data.brews : null,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return Text(AppLocalizations.of(context).dataError);
      }
      if (!snapshot.hasData) return const LinearProgressIndicator();
      final dated = widget.lots
          .where((lot) => DateTime.tryParse(lot.roastDate ?? '') != null)
          .firstOrNull;
      if (dated == null) return const SizedBox.shrink();
      final multiple = widget.lots.length > 1;
      final selected = multiple
          ? widget.lots.where((l) => l.id == selectedBagId).firstOrNull ??
                referenceFreshnessBag(widget.lots) ??
                dated
          : null;
      final s = AppLocalizations.of(context);
      final picker = selected == null
          ? null
          : DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                key: const ValueKey('freshness-bag'),
                value: selected.id,
                isExpanded: true,
                isDense: true,
                style: Theme.of(context).textTheme.bodyMedium,
                selectedItemBuilder: (_) => [
                  for (final lot in widget.lots)
                    Text(
                      '${s.bag} ${bagCode(lot.id)}',
                      overflow: TextOverflow.ellipsis,
                    ),
                ],
                items: [
                  for (final lot in widget.lots)
                    DropdownMenuItem(
                      value: lot.id,
                      child: Text(
                        detailBagLabel(lot, s),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (id) => setState(() => selectedBagId = id),
              ),
            );
      return _CalculatedFreshness(
        bagPicker: picker,
        request: (
          coffee: widget.coffee,
          lots: selected == null ? widget.lots : [selected],
          allLots: widget.allLots,
          coffees: widget.data.coffees,
          brews: stream == null ? widget.data.brews : snapshot.data!,
          components: widget.data.components,
          methods: widget.methods,
          frozenAge: selected == null
              ? widget.frozenAge
              : CoffeeStock(
                  lots: [selected],
                  portions: widget.portions,
                ).frozenOnlyAge,
          now: DateUtils.dateOnly(widget.now ?? DateTime.now()),
        ),
      );
    },
  );
}

class _CalculatedFreshness extends StatefulWidget {
  const _CalculatedFreshness({required this.request, required this.bagPicker});
  final Widget? bagPicker;
  final FreshnessRequest request;
  @override
  State<_CalculatedFreshness> createState() => _CalculatedFreshnessState();
}

class _CalculatedFreshnessState extends State<_CalculatedFreshness> {
  Future<CoffeeFreshness?>? future;
  CoffeeFreshness? value;
  @override
  void initState() {
    super.initState();
    _update();
  }

  @override
  void didUpdateWidget(_CalculatedFreshness oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_sameRequest(widget.request, oldWidget.request)) _update();
  }

  void _update() {
    if (widget.request.brews.length <= 200) {
      value = _prepare(widget.request);
      future = null;
    } else {
      value = null;
      future = compute(
        _prepare,
        widget.request,
        debugLabel: 'coffee-freshness',
      );
    }
  }

  Widget _section(CoffeeFreshness? freshness) {
    if (freshness != null) {
      return FreshnessSection(
        freshness: freshness,
        collapsible: true,
        bagPicker: widget.bagPicker,
      );
    }
    if (widget.bagPicker == null) return const SizedBox.shrink();
    final s = AppLocalizations.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: 8,
        children: [
          Text(s.freshness),
          if (DateTime.tryParse(widget.request.lots.single.roastDate ?? '') ==
              null)
            Text(s.freshnessCalendarNoDate),
        ],
      ),
      subtitle: widget.bagPicker,
    );
  }

  @override
  Widget build(BuildContext context) => future == null
      ? _section(value)
      : FutureBuilder<CoffeeFreshness?>(
          future: future,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Text(AppLocalizations.of(context).dataError);
            }
            return snapshot.connectionState == ConnectionState.done
                ? _section(snapshot.data)
                : const LinearProgressIndicator();
          },
        );
}

// The detail sheet filters a fresh list of active lots on every rebuild.
// The other collections are immutable journal or analytics snapshots.
bool _sameRequest(FreshnessRequest a, FreshnessRequest b) =>
    a.coffee == b.coffee &&
    listEquals(a.lots, b.lots) &&
    a.allLots == b.allLots &&
    a.coffees == b.coffees &&
    a.brews == b.brews &&
    a.components == b.components &&
    a.methods == b.methods &&
    a.frozenAge == b.frozenAge &&
    a.now == b.now;

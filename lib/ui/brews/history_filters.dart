import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/coffee_selection_sheet.dart';
import 'package:holybeans/ui/brews/history_tool_filter.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';
import 'package:holybeans/ui/core/regional_dates.dart';

/// Filters of the brew history. Owned by the shell, so other screens (e.g.
/// a method's brews in Equipment) can open the history already filtered.
class HistoryFilters extends ChangeNotifier {
  /// Archived brews are listed too. Set from its own button, outside the
  /// filters, so it neither counts as one nor is cleared with them.
  bool showArchived = false;
  String? coffeeId;
  ({String id, String name})? water;
  String? methodId;
  String? methodName;
  String? grinderName;
  List<String> toolIds = const [];
  DateTimeRange? dateRange;
  double? minimumRating;
  int navigationRevision = 0;

  void resetForNavigation() {
    clearAll();
    navigationRevision++;
  }

  int get activeCount =>
      [
        coffeeId != null,
        water != null,
        methodName != null,
        grinderName != null,
        dateRange != null,
        minimumRating != null,
      ].where((active) => active).length +
      toolIds.length;

  /// Applies [change] to the fields and notifies listeners.
  void update(VoidCallback change) {
    change();
    notifyListeners();
  }

  void clearAll() {
    coffeeId = null;
    water = null;
    methodId = null;
    methodName = null;
    grinderName = null;
    toolIds = const [];
    dateRange = null;
    minimumRating = null;
  }
}

/// Opens every filter of the history in a sheet that follows [filters] as
/// they change.
Future<void> showHistoryFilters(
  BuildContext context,
  HistoryFilters filters, {
  required List<Coffee> coffees,
  required List<String> methods,
  List<String> grinders = const [],
  Map<String, String> waters = const {},
  List<MethodTool> tools = const [],
}) async {
  final s = AppLocalizations.of(context);

  await showJournalSheet<void>(
    context,
    (_) => ListenableBuilder(
      listenable: filters,
      builder: (context, _) {
        final today = DateUtils.dateOnly(DateTime.now());
        final range = filters.dateRange;
        final chosen = coffees
            .where((c) => c.id == filters.coffeeId)
            .firstOrNull;
        final rating = filters.minimumRating;
        final theme = Theme.of(context);
        return JournalSheet(
          key: const ValueKey('history-filter-sheet'),
          title: s.historyFilters,
          footer: Row(
            children: [
              if (filters.activeCount > 0) ...[
                Flexible(
                  child: TextButton(
                    onPressed: () => filters.update(filters.clearAll),
                    child: Text(s.clearFilters, textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(s.viewResults, textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
          children: [
            _FilterRow(
              key: const ValueKey('history-bean-filter'),
              label: s.coffeeBlock,
              icon: Icons.coffee_outlined,
              value: chosen?.name,
              empty: s.anyBean,
              onTap: () async {
                final picked = await showJournalSheet<String>(
                  context,
                  (_) => CoffeeSelectionSheet(
                    coffees: coffees,
                    allowAny: true,
                    selected: filters.coffeeId,
                  ),
                );
                if (picked != null && context.mounted) {
                  filters.update(
                    () => filters.coffeeId = picked.isEmpty ? null : picked,
                  );
                }
              },
            ),
            const Divider(height: 1, indent: 50),
            _FilterRow(
              key: const ValueKey('history-method-filter'),
              label: s.method,
              icon: Icons.coffee_maker_outlined,
              value: filters.methodName,
              empty: s.anyMethod,
              onTap: () async {
                final name = await showJournalSheet<String>(
                  context,
                  (_) => _EquipmentChoices(
                    choices: {for (final name in methods) name: name},
                    title: s.selectMethod,
                    hint: s.searchMethodHint,
                    any: s.anyMethod,
                    noMatches: s.methodNoMatch,
                    searchKey: 'history-method-search',
                    selected: filters.methodName,
                  ),
                );
                if (name != null && context.mounted) {
                  filters.update(() {
                    filters.methodId = null;
                    filters.methodName = name.isEmpty ? null : name;
                  });
                }
              },
            ),
            const Divider(height: 1, indent: 50),
            _FilterRow(
              key: const ValueKey('history-grinder-filter'),
              label: s.grinder,
              icon: Icons.blender_outlined,
              value: filters.grinderName,
              empty: s.anyGrinder,
              onTap: () async {
                final name = await showJournalSheet<String>(
                  context,
                  (_) => _EquipmentChoices(
                    choices: {for (final name in grinders) name: name},
                    title: s.selectGrinder,
                    hint: s.searchGrinderHint,
                    any: s.anyGrinder,
                    noMatches: s.grinderNoMatch,
                    searchKey: 'history-grinder-search',
                    selected: filters.grinderName,
                  ),
                );
                if (name != null && context.mounted) {
                  filters.update(
                    () => filters.grinderName = name.isEmpty ? null : name,
                  );
                }
              },
            ),
            const Divider(height: 1, indent: 50),
            if (waters.isNotEmpty || filters.water != null) ...[
              _FilterRow(
                key: const ValueKey('history-water-filter'),
                label: s.waterProfile,
                icon: Icons.water_drop_outlined,
                value: waters[filters.water?.id] ?? filters.water?.name,
                empty: s.historyAnyWater,
                onTap: () async {
                  final id = await showJournalSheet<String>(
                    context,
                    (_) => _EquipmentChoices(
                      choices: waters,
                      selected: filters.water?.id,
                      title: s.waterProfile,
                      hint: s.waterSearch,
                      any: s.historyAnyWater,
                      noMatches: s.waterNoMatches,
                      searchKey: 'history-water-search',
                    ),
                  );
                  if (id != null && context.mounted) {
                    filters.update(
                      () => filters.water = id.isEmpty
                          ? null
                          : (id: id, name: waters[id]!),
                    );
                  }
                },
              ),
              const Divider(height: 1, indent: 50),
            ],
            _FilterRow(
              key: const ValueKey('history-tool-filter'),
              label: s.methodTools,
              icon: Icons.tune_rounded,
              value: filters.toolIds.isEmpty
                  ? null
                  : s.historySelectedAccessories(filters.toolIds.length),
              empty: s.historyAnyAccessory,
              onTap: () => showJournalSheet<void>(
                context,
                (_) => ToolSelectionSheet(
                  tools: tools,
                  selected: filters.toolIds,
                  onChanged: (ids) =>
                      filters.update(() => filters.toolIds = ids),
                ),
              ),
            ),
            const Divider(height: 20),
            _FilterRow(
              key: const ValueKey('history-date-filter'),
              label: s.date,
              icon: Icons.calendar_today_outlined,
              value: range == null
                  ? null
                  : s.historyDateRangeValue(
                      formatRegionalDate(range.start, regionalLocale),
                      formatRegionalDate(range.end, regionalLocale),
                    ),
              empty: s.anyDate,
              onTap: () => _chooseDateRange(context, filters),
            ),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final (key, label, start) in [
                  ('today', s.today, today),
                  (
                    'week',
                    s.historyLastSevenDays,
                    DateTime(today.year, today.month, today.day - 6),
                  ),
                  (
                    'month',
                    s.historyThisMonth,
                    DateTime(today.year, today.month),
                  ),
                ])
                  ChoiceChip(
                    key: ValueKey('history-period-$key'),
                    label: Text(label),
                    shape: const StadiumBorder(),
                    showCheckmark: false,
                    selected: range?.start == start && range?.end == today,
                    onSelected: (on) => filters.update(
                      () => filters.dateRange = on
                          ? DateTimeRange(start: start, end: today)
                          : null,
                    ),
                  ),
              ],
            ),
            const Divider(height: 24),
            _FilterRow(
              key: const ValueKey('history-rating-filter'),
              label: s.minimumRating,
              icon: Icons.star_outline_rounded,
              value: rating == null ? null : '${_score(rating)}+',
              empty: s.noMinimum,
              onTap: () async {
                final picked = await showJournalSheet<double>(
                  context,
                  (_) => _Ratings(selected: rating),
                );
                if (picked != null && context.mounted) {
                  filters.update(
                    () => filters.minimumRating = picked < 0 ? null : picked,
                  );
                }
              },
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: Text(
                s.historyRatingFilterBehavior,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        );
      },
    ),
  );
}

class _FilterRow extends StatelessWidget {
  const _FilterRow({
    required super.key,
    required this.label,
    required this.icon,
    required this.value,
    required this.empty,
    required this.onTap,
  });
  final String label;
  final String empty;
  final String? value;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      leading: Icon(icon),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: onTap,
      title: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        spacing: 10,
        overflowSpacing: 3,
        children: [
          Text(label, style: theme.textTheme.titleSmall),
          Text(
            value ?? empty,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: value == null
                  ? theme.colorScheme.onSurfaceVariant
                  : theme.colorScheme.primary,
              fontWeight: value == null ? null : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EquipmentChoices extends StatefulWidget {
  const _EquipmentChoices({
    required this.choices,
    required this.selected,
    required this.title,
    required this.hint,
    required this.any,
    required this.noMatches,
    required this.searchKey,
  });
  final Map<String, String> choices;
  final String title;
  final String hint;
  final String any;
  final String noMatches;
  final String searchKey;
  final String? selected;
  @override
  State<_EquipmentChoices> createState() => _EquipmentChoicesState();
}

class _EquipmentChoicesState extends State<_EquipmentChoices> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final needle = foldSuggestion(query);
    final matches = widget.choices.entries
        .where((m) => foldSuggestion(m.value).contains(needle))
        .toList();
    return JournalSheet(
      title: widget.title,
      search: SheetSearch(
        fieldKey: ValueKey(widget.searchKey),
        hint: widget.hint,
        onChanged: (value) => setState(() => query = value),
      ),
      list: SliverList.builder(
        itemCount: matches.length,
        itemBuilder: (context, i) => SheetChoice(
          label: matches[i].value,
          selected: widget.selected == matches[i].key,
          onTap: () => Navigator.pop(context, matches[i].key),
        ),
      ),
      children: [
        if (needle.isEmpty)
          SheetChoice(
            label: widget.any,
            icon: Icons.all_inclusive_rounded,
            selected: widget.selected == null,
            onTap: () => Navigator.pop(context, ''),
          ),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(widget.noMatches),
          ),
      ],
    );
  }
}

String _score(double v) =>
    formatDecimal(v, pattern: '0.#', locale: regionalLocale.toString());

class _Ratings extends StatelessWidget {
  const _Ratings({required this.selected});
  final double? selected;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final c = Theme.of(context).colorScheme;
    return JournalSheet(
      title: s.minimumRating,
      children: [
        SheetChoice(
          label: s.noMinimum,
          icon: Icons.star_border_rounded,
          selected: selected == null,
          onTap: () => Navigator.pop(context, -1.0),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, box) {
            final columns =
                ((box.maxWidth + 6) /
                        MediaQuery.textScalerOf(context).scale(56))
                    .floor()
                    .clamp(1, 5);
            return Wrap(
              spacing: 6,
              runSpacing: 8,
              children: [
                for (var n = 0; n <= 20; n++)
                  SizedBox(
                    width: (box.maxWidth + 6) / columns - 6,
                    child: Semantics(
                      selected: selected == n / 2,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          backgroundColor: selected == n / 2
                              ? c.primaryContainer
                              : c.surface,
                          foregroundColor: selected == n / 2
                              ? c.onPrimaryContainer
                              : c.onSurface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                          minimumSize: const Size(0, 48),
                          padding: const EdgeInsets.symmetric(vertical: 10),
                        ),
                        onPressed: () => Navigator.pop(context, n / 2),
                        child: Text(_score(n / 2)),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
          child: Text(s.ratingZeroHint),
        ),
      ],
    );
  }
}

/// Asks for the first and last day, in the device's regional format.
Future<void> _chooseDateRange(
  BuildContext context,
  HistoryFilters filters,
) async {
  final strings = AppLocalizations.of(context);
  final deviceLocale = regionalLocale;
  final today = DateUtils.dateOnly(DateTime.now());
  final selectedStart = await showDatePicker(
    context: context,
    locale: deviceLocale,
    helpText: strings.selectStartDate,
    initialDate: filters.dateRange?.start ?? today,
    firstDate: DateTime(1900),
    lastDate: DateTime(2100, 12, 31),
  );
  if (selectedStart == null || !context.mounted) return;

  final start = DateUtils.dateOnly(selectedStart);
  final currentEnd = filters.dateRange?.end;
  final selectedEnd = await showDatePicker(
    context: context,
    locale: deviceLocale,
    helpText: strings.selectEndDate,
    initialDate: currentEnd == null || currentEnd.isBefore(start)
        ? start
        : currentEnd,
    firstDate: start,
    lastDate: DateTime(2100, 12, 31),
  );
  if (selectedEnd != null && context.mounted) {
    filters.update(
      () => filters.dateRange = DateTimeRange(
        start: start,
        end: DateUtils.dateOnly(selectedEnd),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/data/repositories/history_query.dart';
import 'package:holybeans/domain/list_options.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/brew_card.dart';
import 'package:holybeans/ui/brews/history_filter_chips.dart';
import 'package:holybeans/ui/brews/history_filters.dart';
import 'package:holybeans/ui/brews/history_view_model.dart';
import 'package:holybeans/ui/brews/paged_history_view_model.dart';
import 'package:holybeans/ui/core/journal_search_toolbar.dart';
import 'package:holybeans/ui/core/page_layout.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:intl/intl.dart';

/// Brew history grouped by day, with search and filters.
class HistoryTab extends StatefulWidget {
  const HistoryTab({
    super.key,
    required this.data,
    required this.actions,
    required this.filters,
    this.brewAction,
    this.options = const ListOptions(),
    this.onOptionsChanged,
  });

  final JournalData data;
  final JournalActions actions;
  final HistoryFilters filters;
  final Widget? brewAction;

  /// Order and archived brews, kept by the shell between launches.
  final ListOptions options;
  final ValueChanged<ListOptions>? onOptionsChanged;

  @override
  State<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends State<HistoryTab> {
  final search = TextEditingController();
  late final HistoryViewModel model = widget.data.reads == null
      ? HistoryViewModel()
      : PagedHistoryViewModel(widget.data.reads!);
  late int navigationRevision = filters.navigationRevision;

  HistoryFilters get filters => widget.filters;
  ListOptions get options => widget.options;
  bool get ascending => options.brewsAscending;

  void _change(ListOptions changed) => widget.onOptionsChanged?.call(changed);

  /// Lists or hides archived brews, and remembers the choice.
  void _toggleArchived() {
    final show = !filters.showArchived;
    filters.update(() => filters.showArchived = show);
    _change(options.copyWith(showArchivedBrews: show));
  }

  @override
  void initState() {
    super.initState();
    search.addListener(_refresh);
    filters.addListener(_refresh);
    _updateSearch();
  }

  @override
  void didUpdateWidget(HistoryTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filters != widget.filters) {
      oldWidget.filters.removeListener(_refresh);
      widget.filters.addListener(_refresh);
    }
    _updateSearch();
  }

  @override
  void dispose() {
    filters.removeListener(_refresh);
    search.dispose();
    model.dispose();
    super.dispose();
  }

  void _refresh() {
    if (navigationRevision != filters.navigationRevision) {
      navigationRevision = filters.navigationRevision;
      search.clear();
    }
    _updateSearch();
    setState(() {});
  }

  HistoryQuery get _query {
    final range = filters.dateRange;
    return (
      text: foldSuggestion(search.text),
      archived: filters.showArchived,
      ascending: ascending,
      coffeeId: filters.coffeeId,
      waterProfileId: filters.water?.id,
      methodId: filters.methodId,
      methodName: filters.methodName,
      grinderName: filters.grinderName,
      toolIds: filters.toolIds,
      startMs: range == null
          ? null
          : DateTime(
              range.start.year,
              range.start.month,
              range.start.day,
            ).millisecondsSinceEpoch,
      endMs: range == null
          ? null
          : nextLocalDayStart(range.end).millisecondsSinceEpoch,
      minimumRating: filters.minimumRating,
    );
  }

  void _updateSearch() => model.update(widget.data, _query);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) => _buildList(context),
  );

  Widget _buildList(BuildContext context) {
    final coffees = widget.data.coffees;
    final s = AppLocalizations.of(context);
    final query = _query.text;
    final activeFilterCount = filters.activeCount;
    final header = SliverToBoxAdapter(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          JournalSearchToolbar(
            controller: search,
            actions: [
              IconButton(
                key: const ValueKey('history-filter-button'),
                tooltip: activeFilterCount == 0
                    ? s.historyFilters
                    : s.historyActiveFilters(activeFilterCount),
                onPressed: () => showHistoryFilters(
                  context,
                  filters,
                  coffees: model.coffeeOptions,
                  tools: model.toolOptions,
                  grinders: model.grinders,
                  waters: model.waters,
                  methods: {...model.methods, ?filters.methodName}.toList()
                    ..sort(
                      (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
                    ),
                ),
                icon: Badge(
                  isLabelVisible: activeFilterCount > 0,
                  label: Text('$activeFilterCount'),
                  child: const Icon(Icons.filter_list_rounded),
                ),
              ),
              IconButton(
                key: const ValueKey('history-show-archived'),
                tooltip: filters.showArchived
                    ? s.hideArchivedBrews
                    : s.showArchivedBrews,
                isSelected: filters.showArchived,
                style: IconButton.styleFrom(
                  backgroundColor: filters.showArchived
                      ? Theme.of(context).colorScheme.primaryContainer
                      : null,
                  foregroundColor: filters.showArchived
                      ? Theme.of(context).colorScheme.onPrimaryContainer
                      : null,
                ),
                onPressed: _toggleArchived,
                icon: const Icon(Icons.archive_outlined),
                selectedIcon: const Icon(Icons.archive_rounded),
              ),
              PopupMenuButton<bool>(
                key: const ValueKey('history-sort'),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
                color: Theme.of(context).colorScheme.surfaceContainerLowest,
                tooltip:
                    '${s.sortBrews}: ${ascending ? s.orderOld : s.orderNew}',
                icon: const Icon(Icons.sort_rounded),
                itemBuilder: (_) => [
                  CheckedPopupMenuItem(
                    value: true,
                    checked: ascending,
                    child: Text(s.orderOld),
                  ),
                  CheckedPopupMenuItem(
                    value: false,
                    checked: !ascending,
                    child: Text(s.orderNew),
                  ),
                ],
                onSelected: (value) =>
                    _change(options.copyWith(brewsAscending: value)),
              ),
            ],
          ),
          if (activeFilterCount > 0) ...[
            const SizedBox(height: 8),
            HistoryFilterChips(
              filters: filters,
              coffees: coffees,
              waters: model.waters,
              tools: model.toolOptions,
            ),
          ],
          const SizedBox(height: 12),
          if (model.length == 0 && widget.brewAction != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: widget.brewAction,
            ),
          if (model.error != null && model is PagedHistoryViewModel)
            TextButton(
              onPressed: (model as PagedHistoryViewModel).retry,
              child: Text(s.dataError),
            ),
          if (model.busy)
            const LinearProgressIndicator(
              key: ValueKey('history-search-progress'),
            ),
          if (!model.busy && model.length == 0)
            EmptyMessage(
              model.error != null
                  ? s.dataError
                  : query.isEmpty && activeFilterCount == 0
                  ? s.noBrews
                  : s.noMatchingBrews,
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: CustomScrollView(
        semanticChildCount: model.length,
        slivers: [
          header,
          for (final section in model.months)
            SliverMainAxisGroup(
              slivers: [
                _monthHeading(
                  context,
                  section.month,
                  first: section.start == 0,
                ),
                _monthBrews(section.start, section.count),
              ],
            ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      ),
    );
  }

  Widget _monthBrews(int start, int count) => SliverList(
    delegate: SliverChildBuilderDelegate(
      (context, index) {
        // Flutter lays out the first or last item of offscreen slivers to
        // estimate their extent. Keep that from fetching evicted pages.
        if (index == 0 || index == count + 1) return const SizedBox(height: 4);
        return _brewRow(context, start + index - 1, index == 1);
      },
      childCount: count + 2,
      semanticIndexOffset: start,
      semanticIndexCallback: (_, index) =>
          index == 0 || index == count + 1 ? null : index - 1,
    ),
  );

  Widget _brewRow(BuildContext context, int index, bool firstOfMonth) {
    final brew = model.brewAt(index);
    if (brew == null) {
      return SizedBox(
        height: 120,
        child: Center(
          child: model.error != null && model is PagedHistoryViewModel
              ? TextButton(
                  onPressed: (model as PagedHistoryViewModel).retry,
                  child: Text(AppLocalizations.of(context).dataError),
                )
              : const CircularProgressIndicator(),
        ),
      );
    }
    final card = BrewCard(
      brew: brew,
      data: widget.data,
      actions: widget.actions,
      showDate: false,
    );
    final previous = firstOfMonth ? null : model.brewAt(index - 1);
    if (previous != null &&
        _sameLocalDay(previous.brewedAtMs, brew.brewedAtMs)) {
      return card;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [_dayHeader(context, brew.brewedAtMs), card],
    );
  }

  Widget _monthHeading(
    BuildContext context,
    DateTime date, {
    required bool first,
  }) {
    final theme = Theme.of(context);
    final locale = AppLocalizations.of(context).localeName;
    final month = DateFormat.yMMMM(locale).format(date);
    final title = Semantics(
      header: true,
      child: Text(
        toBeginningOfSentenceCase(month),
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
    );
    final action = widget.brewAction;
    Widget heading({required bool showAction}) => PinnedHeaderSliver(
      child: ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: JournalHeading(
          title: title,
          // Reserve the button's space so cards don't jump when the month pins.
          action: action == null
              ? const SizedBox.shrink()
              : Visibility(
                  visible: showAction,
                  maintainSize: true,
                  maintainAnimation: true,
                  maintainState: true,
                  child: action,
                ),
        ),
      ),
    );

    final active = heading(showAction: true);
    if (first || action == null) return active;
    final inactive = heading(showAction: false);
    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final atTop =
            constraints.remainingPaintExtent >=
            constraints.viewportMainAxisExtent;
        return atTop ? active : inactive;
      },
    );
  }

  static bool _sameLocalDay(int firstMs, int secondMs) {
    final first = DateTime.fromMillisecondsSinceEpoch(firstMs);
    final second = DateTime.fromMillisecondsSinceEpoch(secondMs);
    return first.year == second.year &&
        first.month == second.month &&
        first.day == second.day;
  }

  Widget _dayHeader(BuildContext context, int brewedAtMs) {
    final s = AppLocalizations.of(context);
    final day = DateTime.fromMillisecondsSinceEpoch(brewedAtMs);
    final now = DateTime.now();
    final label = _sameLocalDay(brewedAtMs, now.millisecondsSinceEpoch)
        ? s.today
        : _sameLocalDay(
            brewedAtMs,
            DateTime(now.year, now.month, now.day - 1).millisecondsSinceEpoch,
          )
        ? s.yesterday
        : toBeginningOfSentenceCase(
            DateFormat('EEEE d', s.localeName).format(day),
          );
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 4),
      child: Semantics(
        header: true,
        child: Text(
          label,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

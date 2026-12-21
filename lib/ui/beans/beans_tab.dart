import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/bean_exchange.dart';
import 'package:holybeans/domain/bean_roaster_groups.dart';
import 'package:holybeans/domain/freshness_order.dart';
import 'package:holybeans/domain/list_options.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bean_card.dart';
import 'package:holybeans/ui/beans/bean_list_data.dart';
import 'package:holybeans/ui/beans/roaster_group_header.dart';
import 'package:holybeans/ui/beans/share_bean_file.dart';
import 'package:holybeans/ui/core/journal_search_toolbar.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';
import 'package:holybeans/ui/core/page_layout.dart';
import 'package:holybeans/ui/core/swipe_actions.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';

/// Beans: Available, Frozen and Archived tabs with search, sort, favourites
/// first and card density.
class BeansTab extends StatefulWidget {
  const BeansTab({
    super.key,
    required this.data,
    required this.actions,
    required this.tabs,
    required this.onOpenCalendar,
    this.options = const ListOptions(),
    this.onOptionsChanged,
  });

  final JournalData data;
  final VoidCallback onOpenCalendar;
  final JournalActions actions;

  /// Sort and density, kept by the shell between launches.
  final ListOptions options;
  final ValueChanged<ListOptions>? onOptionsChanged;

  /// Owned by the shell so other tabs can open a given bean tab.
  final TabController tabs;

  @override
  State<BeansTab> createState() => _BeansTabState();
}

class _BeansTabState extends State<BeansTab> {
  final search = TextEditingController();
  final _expandedRoasters = <(int, String)>{};
  (JournalData, List<FrozenPortion>)? _listKey;
  late BeanListData _aggregates;

  Set<String>? _selected;
  bool _sharing = false;

  void _toggleSelection(String id) => setState(() {
    final selected = _selected ??= {};
    if (!selected.remove(id)) selected.add(id);
  });

  Future<void> _shareSelected() async {
    final selected = _selected!;
    setState(() => _sharing = true);
    try {
      final data = widget.data;
      final coffees = data.coffees
          .where((coffee) => selected.contains(coffee.id))
          .toList();
      final cards = [
        for (final coffee in coffees)
          sharedBeanFromCoffee(coffee, data.componentsOf(coffee.id), [
            for (final lot in data.lots)
              if (lot.coffeeId == coffee.id) lot,
          ]),
      ];
      if (await shareBeanFile(
            context,
            cards,
            'HolyBeans.$beanFileExtension',
            store: widget.actions.read.photos,
            covers: {
              for (final (i, coffee) in coffees.indexed)
                cards[i]: ?data.coverOf(coffee.id),
            },
          ) &&
          mounted) {
        setState(() => _selected = null);
      }
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        showOperationError(
          context,
          error,
          AppLocalizations.of(context).shareFailed,
        );
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  ListOptions get options => widget.options;
  bool get archivedTab => widget.tabs.index == 2;
  bool get frozenTab => widget.tabs.index == 1;
  int get sortMode =>
      (archivedTab
              ? options.archivedBeanSort
              : frozenTab
              ? options.frozenBeanSort
              : options.beanSort)
          .index;
  bool get favoritesFirst => options.favoritesFirst;
  bool get ascending => archivedTab
      ? options.archivedBeansAscending
      : frozenTab
      ? options.frozenBeansAscending
      : options.beansAscending;
  bool get compact =>
      archivedTab ? options.archivedBeansCompact : options.beansCompact;

  void _change(ListOptions changed) => widget.onOptionsChanged?.call(changed);

  JournalActions get actions => widget.actions;

  @override
  void initState() {
    super.initState();
    search.addListener(_refresh);
    widget.tabs.addListener(_onTabChanged);
  }

  @override
  void didUpdateWidget(BeansTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.coffees != widget.data.coffees && _selected != null) {
      _selected!.retainAll(widget.data.coffees.map((coffee) => coffee.id));
    }
    if (oldWidget.tabs != widget.tabs) {
      oldWidget.tabs.removeListener(_onTabChanged);
      widget.tabs.addListener(_onTabChanged);
    }
  }

  @override
  void dispose() {
    widget.tabs.removeListener(_onTabChanged);
    search.dispose();
    super.dispose();
  }

  void _refresh() => setState(() {});

  void _onTabChanged() {
    if (!widget.tabs.indexIsChanging) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final key = (widget.data, actions.read.portions);
    if (key != _listKey) {
      _listKey = key;
      _aggregates = BeanListData(key.$1, key.$2);
    }
    final s = AppLocalizations.of(context);
    final query = foldSuggestion(search.text);
    final mostRecentBrewByCoffee = _aggregates.lastBrewAt;
    final latestRoastDateByCoffee = _aggregates.latestRoastDates;
    final oldestFrozenDates = _aggregates.oldestFrozenDates;
    final counts = _aggregates.tabs.map((coffees) => coffees.length).toList();
    final visible = _aggregates.tabs[widget.tabs.index].where((coffee) {
      return query.isEmpty ||
          _aggregates.searchText[coffee.id]!.contains(query);
    }).toList();
    int compareName(Coffee first, Coffee second) {
      final byName = first.name.toLowerCase().compareTo(
        second.name.toLowerCase(),
      );
      return byName != 0
          ? (ascending ? byName : -byName)
          : first.id.compareTo(second.id);
    }

    visible.sort((first, second) {
      if (favoritesFirst && first.isFavorite != second.isFavorite) {
        return first.isFavorite ? -1 : 1;
      }
      switch (sortMode) {
        case 1:
          final firstBrew = mostRecentBrewByCoffee[first.id];
          final secondBrew = mostRecentBrewByCoffee[second.id];
          if (firstBrew == null) {
            return secondBrew == null ? compareName(first, second) : 1;
          }
          if (secondBrew == null) return -1;
          final byBrew = ascending
              ? firstBrew.compareTo(secondBrew)
              : secondBrew.compareTo(firstBrew);
          return byBrew != 0 ? byBrew : compareName(first, second);
        case 2:
          final firstRoast = latestRoastDateByCoffee[first.id];
          final secondRoast = latestRoastDateByCoffee[second.id];
          if (firstRoast == null) {
            return secondRoast == null ? compareName(first, second) : 1;
          }
          if (secondRoast == null) return -1;
          final byRoastDate = ascending
              ? firstRoast.compareTo(secondRoast)
              : secondRoast.compareTo(firstRoast);
          return byRoastDate != 0 ? byRoastDate : compareName(first, second);
        case 4:
          final firstDate = oldestFrozenDates[first.id];
          final secondDate = oldestFrozenDates[second.id];
          if (firstDate == null) {
            return secondDate == null ? compareName(first, second) : 1;
          }
          if (secondDate == null) return -1;
          final byDate = firstDate.compareTo(secondDate);
          return byDate != 0
              ? (ascending ? byDate : -byDate)
              : compareName(first, second);
        case 3:
          final byFreshness = compareFreshness(
            actions.read.freshnessToday(first),
            actions.read.freshnessToday(second),
            ascending: ascending,
          );
          return byFreshness != 0 ? byFreshness : compareName(first, second);
        default:
          return compareName(first, second);
      }
    });
    return Column(
      children: [
        TabBar(
          key: const ValueKey('bean-tabs'),
          controller: widget.tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            for (final (index, label) in [
              s.beansAvailable,
              s.beansFrozen,
              s.beansArchived,
            ].indexed)
              Tab(child: Text('$label (${counts[index]})', maxLines: 1)),
          ],
        ),
        if (_selected case final selected?)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              IconButton(
                tooltip: s.cancel,
                icon: const Icon(Icons.close),
                onPressed: _sharing
                    ? null
                    : () => setState(() => _selected = null),
              ),
              TextButton.icon(
                onPressed: selected.isEmpty || _sharing ? null : _shareSelected,
                icon: const Icon(Icons.ios_share_rounded),
                label: Text('${s.share} (${selected.length})'),
              ),
            ],
          ),
        Expanded(child: _beanList(context, visible, query)),
      ],
    );
  }

  Widget _beanList(BuildContext context, List<Coffee> visible, String query) {
    final rows = <Object>[];
    if (options.beansByRoaster) {
      final fresh = _aggregates.freshGrams;
      final frozen = _aggregates.frozenGrams;
      final byId = {for (final coffee in visible) coffee.id: coffee};
      final groups = groupBeansByRoaster([
        for (final coffee in visible)
          (
            id: coffee.id,
            roaster: coffee.roaster,
            grams: frozenTab ? frozen[coffee.id] : fresh[coffee.id],
            phase: archivedTab || frozenTab || (fresh[coffee.id] ?? 1) <= 0
                ? null
                : actions.read.freshnessToday(coffee)?.phase,
          ),
      ]);
      for (final group in groups) {
        rows.add(group);
        if (query.isNotEmpty ||
            _expandedRoasters.contains((widget.tabs.index, group.key))) {
          rows.addAll(group.beans.map((bean) => byId[bean.id]!));
        }
      }
    } else {
      rows.addAll(visible);
    }
    return JournalListPage(
      header: _listHeader(context, visible.isEmpty, query),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final row = rows[index];
        if (row is BeanRoasterGroup) {
          final key = (widget.tabs.index, row.key);
          return RoasterGroupHeader(
            group: row,
            showStock: !archivedTab,
            expanded: query.isNotEmpty || _expandedRoasters.contains(key),
            onTap: query.isNotEmpty
                ? null
                : () => setState(() {
                    if (!_expandedRoasters.remove(key)) {
                      _expandedRoasters.add(key);
                    }
                  }),
          );
        }
        final card = _coffeeCard(row as Coffee);
        if (!options.beansByRoaster) return card;

        final first = rows[index - 1] is BeanRoasterGroup;
        final last =
            index == rows.length - 1 || rows[index + 1] is BeanRoasterGroup;
        const corner = Radius.circular(12);
        return Padding(
          padding: EdgeInsetsDirectional.only(
            start: 12,
            top: first ? 0 : 1,
            bottom: last ? 4 : 0,
          ),
          child: CardTheme(
            data: CardTheme.of(context).copyWith(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              margin: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.vertical(
                  top: first ? corner : Radius.zero,
                  bottom: last ? corner : Radius.zero,
                ),
              ),
            ),
            child: card,
          ),
        );
      },
    );
  }

  Widget _listHeader(BuildContext context, bool empty, String query) {
    final s = AppLocalizations.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        JournalSearchToolbar(
          controller: search,
          actions: [
            _viewMenu(context),
            IconButton(
              key: const ValueKey('beans-calendar'),
              tooltip: s.freshnessCalendar,
              onPressed: () {
                FocusManager.instance.primaryFocus?.unfocus();
                widget.onOpenCalendar();
              },
              icon: const Icon(Icons.calendar_month_outlined),
            ),
            _sortMenu(context),
          ],
        ),
        const SizedBox(height: 12),
        if (empty)
          EmptyMessage(
            query.isEmpty
                ? s.noBeans
                : s.noBeansInTab(
                    archivedTab
                        ? s.beansArchived
                        : frozenTab
                        ? s.beansFrozen
                        : s.beansAvailable,
                  ),
          ),
      ],
    );
  }

  Widget _viewMenu(BuildContext context) {
    final s = AppLocalizations.of(context);
    return IconButton(
      key: const ValueKey('beans-view-menu'),
      tooltip:
          '${s.listView}: ${options.beansByRoaster ? s.beansViewRoasters : s.beansViewCoffees}',
      icon: Icon(
        options.beansByRoaster
            ? Icons.workspaces_outline
            : Icons.view_agenda_outlined,
      ),
      onPressed: () async {
        FocusManager.instance.primaryFocus?.unfocus();
        final choice = await showJournalSheet<String>(
          context,
          (sheet) => JournalSheet(
            title: s.menuView,
            children: [
              JournalSegments(
                labels: (s.beansViewCoffees, s.beansViewRoasters),
                keys: (
                  const ValueKey('beans-view-coffees'),
                  const ValueKey('beans-view-roasters'),
                ),
                second: options.beansByRoaster,
                onChanged: (byRoaster) =>
                    Navigator.pop(sheet, byRoaster ? 'roasters' : 'coffees'),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                key: const ValueKey('bean-density-toggle'),
                secondary: const Icon(Icons.view_agenda_outlined),
                title: Text(s.compactCards),
                value: compact,
                onChanged: (_) => Navigator.pop(sheet, 'density'),
              ),
              if (_selected == null) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.checklist_rounded),
                  title: Text(s.selectCoffees),
                  subtitle: Text(s.selectCoffeesHint),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(sheet, 'select'),
                ),
              ],
            ],
          ),
        );
        if (!mounted || choice == null) return;
        if (choice == 'select') {
          setState(() => _selected = {});
          return;
        }
        _change(
          choice == 'density'
              ? archivedTab
                    ? options.copyWith(archivedBeansCompact: !compact)
                    : options.copyWith(beansCompact: !compact)
              : options.copyWith(beansByRoaster: choice == 'roasters'),
        );
      },
    );
  }

  Widget _sortMenu(BuildContext context) {
    final s = AppLocalizations.of(context);
    final directions = _directions(s, sortMode);
    return IconButton(
      key: const ValueKey('bean-sort'),
      tooltip:
          '${s.sortBeans}: ${_beanSortLabel(s, sortMode)}, ${ascending ? directions.$1 : directions.$2}',
      icon: const Icon(Icons.sort_rounded),
      onPressed: () => _openSort(s),
    );
  }

  (String, String) _directions(AppLocalizations s, int mode) => switch (mode) {
    0 => (s.orderAz, s.orderZa),
    3 => (s.orderLater, s.orderUrgent),
    _ => (s.orderOld, s.orderNew),
  };

  Future<void> _openSort(AppLocalizations s) async {
    FocusManager.instance.primaryFocus?.unfocus();
    var mode = sortMode;
    var asc = ascending;
    var favorites = favoritesFirst;
    final tab = widget.tabs.index;
    await showJournalSheet<void>(
      context,
      (_) => StatefulBuilder(
        builder: (context, update) => JournalSheet(
          title: s.sortBeans,
          footer: const SheetDone(),
          children: [
            for (final (index, icon) in [
              (0, Icons.sort_by_alpha_rounded),
              (1, Icons.coffee_outlined),
              (2, Icons.calendar_today_outlined),
              if (tab == 1)
                (4, Icons.ac_unit_rounded)
              else
                (3, Icons.hourglass_bottom_rounded),
            ])
              SheetChoice(
                icon: icon,
                label: _beanSortLabel(s, index),
                selected: mode == index,
                onTap: () => update(() {
                  if (mode == index) return;
                  mode = index;
                  // Names A–Z, newest brews and roasts, most urgent or oldest frozen first.
                  asc = index == 0 || index == 4;
                }),
              ),
            const SizedBox(height: 10),
            JournalSegments(
              labels: _directions(s, mode),
              second: !asc,
              onChanged: (reverse) => update(() => asc = !reverse),
            ),
            const SizedBox(height: 10),
            const Divider(),
            SwitchListTile(
              key: const ValueKey('bean-favorites-first'),
              secondary: const Icon(Icons.star_border_rounded),
              title: Text(s.favoritesFirst),
              value: favorites,
              onChanged: (value) => update(() => favorites = value),
            ),
          ],
        ),
      ),
    );
    // Persist the three choices together on any dismissal.
    if (!mounted ||
        tab != widget.tabs.index ||
        (mode == sortMode && asc == ascending && favorites == favoritesFirst)) {
      return;
    }
    final sort = BeanSort.values[mode];
    final next = options.copyWith(favoritesFirst: favorites);
    _change(switch (tab) {
      2 => next.copyWith(archivedBeanSort: sort, archivedBeansAscending: asc),
      1 => next.copyWith(frozenBeanSort: sort, frozenBeansAscending: asc),
      _ => next.copyWith(beanSort: sort, beansAscending: asc),
    });
  }

  Widget _coffeeCard(Coffee coffee) {
    final s = AppLocalizations.of(context);
    if (_selected case final selected?) {
      return Card(
        child: CheckboxListTile(
          value: selected.contains(coffee.id),
          title: Text(coffee.name),
          subtitle: coffee.roaster.isEmpty ? null : Text(coffee.roaster),
          onChanged: _sharing ? null : (_) => _toggleSelection(coffee.id),
        ),
      );
    }
    return SwipeActions(
      id: coffee.id,
      // Right brews with an available bean; left archives it, or
      // brings an archived one back.
      start: coffee.archivedAtMs == null && widget.tabs.index == 0
          ? SwipeAction(
              icon: Icons.coffee_maker_outlined,
              label: s.actionBrew,
              primary: true,
              run: () => actions.navigation.openBrewForm(
                widget.data.coffees,
                initialCoffeeId: coffee.id,
              ),
            )
          : null,
      end: SwipeAction(
        icon: coffee.archivedAtMs == null
            ? Icons.archive_outlined
            : Icons.unarchive_outlined,
        label: coffee.archivedAtMs == null ? s.archiveBean : s.unarchiveBean,
        run: () => _toggleArchived(coffee),
      ),
      child: BeanCard(
        coffee: coffee,
        archivedRoastDate: archivedTab
            ? _aggregates.latestRoastDates[coffee.id]
            : null,
        stock: _aggregates.stockOf(coffee.id),
        data: widget.data,
        actions: actions,
        compact: compact,
        onSelect: () => _toggleSelection(coffee.id),
      ),
    );
  }

  Future<void> _toggleArchived(Coffee coffee) async {
    if (coffee.archivedAtMs == null) {
      await actions.commands.confirmCoffeeArchive(coffee);
      return;
    }
    try {
      await actions.commands.mutations.setCoffeeArchived(
        coffee.id,
        archived: false,
      );
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        showOperationError(
          context,
          error,
          AppLocalizations.of(context).saveFailed,
        );
      }
    }
  }

  String _beanSortLabel(AppLocalizations s, int mode) => switch (mode) {
    1 => s.sortBeansByRecentBrew,
    2 => s.sortBeansByRoastDate,
    3 => s.sortBeansByFreshness,
    4 => s.sortBeansByFrozenDate,
    _ => s.sortBeansByName,
  };
}

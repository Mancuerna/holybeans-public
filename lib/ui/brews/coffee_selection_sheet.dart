import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';

/// Coffees to filter by, in use first and then finished, each group by
/// name, with a search on the name and roaster.
class CoffeeSelectionSheet extends StatefulWidget {
  const CoffeeSelectionSheet({
    super.key,
    required this.coffees,
    this.allowAny = false,
    this.selected,
    this.subtitleDetail,
  });

  final List<Coffee> coffees;
  final bool allowAny;
  final String? selected;
  final Widget? Function(Coffee)? subtitleDetail;

  @override
  State<CoffeeSelectionSheet> createState() => _CoffeeSelectionSheetState();
}

class _CoffeeSelectionSheetState extends State<CoffeeSelectionSheet> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final needle = foldSuggestion(query);
    final matches =
        widget.coffees
            .where(
              (coffee) =>
                  needle.isEmpty ||
                  foldSuggestion('${coffee.name} ${coffee.roaster}')
                      .contains(needle),
            )
            .toList()
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
    final active = [
      for (final coffee in matches)
        if (coffee.archivedAtMs == null) coffee,
    ];
    final archived = [
      for (final coffee in matches)
        if (coffee.archivedAtMs != null) coffee,
    ];
    Widget tile(Coffee coffee) {
      final detail = widget.subtitleDetail?.call(coffee);
      final roaster = coffee.roaster.trim().isEmpty
          ? null
          : Text(coffee.roaster);
      if (widget.allowAny) {
        return SheetChoice(
          key: ValueKey('history-bean-choice-${coffee.id}'),
          label: coffee.name,
          subtitle: roaster,
          selected: coffee.id == widget.selected,
          onTap: () => Navigator.pop(context, coffee.id),
        );
      }
      return ListTile(
        key: ValueKey('coffee-choice-${coffee.id}'),
        selected: coffee.id == widget.selected,
        title: Text(coffee.name),
        subtitle: detail == null
            ? roaster
            : Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [?roaster, detail],
              ),
        onTap: () => Navigator.pop(context, coffee.id),
      );
    }

    Widget header(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Text(
        text,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
    if (widget.allowAny) {
      final entries = <Object>[
        if (active.isNotEmpty) ...[s.beansAvailable, ...active],
        if (archived.isNotEmpty) ...[s.beansArchived, ...archived],
      ];
      return JournalSheet(
        title: s.chooseBean,
        search: SheetSearch(
          fieldKey: const ValueKey('history-bean-search'),
          hint: s.searchBeanHint,
          onChanged: (value) => setState(() => query = value),
        ),
        list: SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final item = entries[index];
            return item is Coffee ? tile(item) : header(item as String);
          },
        ),
        children: [
          if (needle.isEmpty)
            SheetChoice(
              label: s.anyBean,
              selected: widget.selected == null,
              icon: Icons.all_inclusive_rounded,
              onTap: () => Navigator.pop(context, ''),
            ),
          if (matches.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(s.noMatchingBeans),
            ),
        ],
      );
    }
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                key: const ValueKey('brew-coffee-search'),
                decoration: InputDecoration(
                  labelText: s.search,
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (value) => setState(() => query = value),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  if (matches.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(s.noMatchingBeans),
                    ),
                  if (active.isNotEmpty) ...[
                    header(s.beansAvailable),
                    ...active.map(tile),
                  ],
                  if (archived.isNotEmpty) ...[
                    header(s.beansArchived),
                    ...archived.map(tile),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

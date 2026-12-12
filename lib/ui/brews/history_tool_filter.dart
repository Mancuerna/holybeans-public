import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/history_tools.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';

class ToolSelectionSheet extends StatefulWidget {
  const ToolSelectionSheet({
    super.key,
    required this.tools,
    required this.selected,
    required this.onChanged,
  });

  final List<MethodTool> tools;
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;

  @override
  State<ToolSelectionSheet> createState() => _ToolSelectionSheetState();
}

class _ToolSelectionSheetState extends State<ToolSelectionSheet> {
  late final selected = widget.selected.toSet();
  String query = '';

  void change(VoidCallback update) {
    setState(update);
    widget.onChanged(List.unmodifiable(selected));
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final needle = foldSuggestion(query);
    final tools = HistoryTools(widget.tools);
    final matches = tools.options
        .where((tool) => foldSuggestion(tool.name).contains(needle))
        .toList();
    return JournalSheet(
      title: s.methodTools,
      search: SheetSearch(
        fieldKey: const ValueKey('history-tool-search'),
        hint: s.searchToolHint,
        onChanged: (value) => setState(() => query = value),
      ),
      footer: const SheetDone(),
      list: SliverList.builder(
        itemCount: matches.length,
        itemBuilder: (context, index) {
          final tool = matches[index];
          final aliases = tools.groups([tool.id]).single;
          return CheckboxListTile(
            key: ValueKey('history-tool-choice-${tool.id}'),
            title: Text(tool.name),
            subtitle: tool.archivedAtMs == null ? null : Text(s.archived),
            value: selected.any(aliases.contains),
            onChanged: (value) => change(() {
              if (value == true) {
                selected.add(tool.id);
              } else {
                selected.removeWhere(aliases.contains);
              }
            }),
          );
        },
      ),
      children: [
        if (needle.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 2, 5, 12),
            child: Text(
              s.historyAccessoriesHint,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
        SheetChoice(
          key: const ValueKey('history-any-tool'),
          label: s.historyAnyAccessory,
          selected: selected.isEmpty,
          icon: Icons.all_inclusive_rounded,
          onTap: () => change(selected.clear),
        ),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(s.historyNoMatchingAccessories),
          ),
      ],
    );
  }
}

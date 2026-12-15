import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/page_layout.dart';

Future<T?> showJournalSheet<T>(BuildContext context, WidgetBuilder builder) =>
    showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: builder,
    );

/// Keeps the heading and actions reachable while the choices scroll. In a
/// short window (e.g. landscape with a keyboard) let everything scroll together.
class JournalSheet extends StatelessWidget {
  const JournalSheet({
    super.key,
    required this.title,
    required this.children,
    this.footer,
    this.subtitle,
    this.search,
    this.list,
  });
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final Widget? footer;
  final Widget? search;
  final Widget? list;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style:
                      (subtitle == null
                              ? theme.textTheme.titleLarge
                              : theme.textTheme.titleMedium)
                          ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (subtitle case final value? when value.isNotEmpty)
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall,
                ),
            ],
          ),
        ),
        const CloseButton(),
      ],
    );
    final bottom = footer == null
        ? null
        : Padding(padding: const EdgeInsets.only(top: 12), child: footer);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          MediaQuery.viewInsetsOf(context).bottom + 16,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .83,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final short =
                  box.maxHeight < MediaQuery.textScalerOf(context).scale(270);
              final body = CustomScrollView(
                shrinkWrap: search == null,
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (short && search == null) heading,
                        ...children,
                      ],
                    ),
                  ),
                  ?list,
                  if (short && bottom != null)
                    SliverToBoxAdapter(child: bottom),
                ],
              );
              if (short && search == null) return body;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Visibility(
                    visible: !short,
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: heading,
                    ),
                  ),
                  ?search,
                  Flexible(
                    fit: search == null ? FlexFit.loose : FlexFit.tight,
                    child: body,
                  ),
                  if (!short && bottom != null) bottom,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class SheetSearch extends StatefulWidget {
  const SheetSearch({
    super.key,
    required this.fieldKey,
    required this.hint,
    required this.onChanged,
  });
  final Key fieldKey;
  final String hint;
  final ValueChanged<String> onChanged;
  @override
  State<SheetSearch> createState() => _SheetSearchState();
}

class _SheetSearchState extends State<SheetSearch> {
  final controller = TextEditingController();
  @override
  void initState() {
    super.initState();
    controller.addListener(_search);
  }

  void _search() => widget.onChanged(controller.text);
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: SearchField(
      fieldKey: widget.fieldKey,
      label: widget.hint,
      controller: controller,
      rounded: true,
      fillColor: Theme.of(context).colorScheme.surface,
      compact: true,
    ),
  );
}

class SheetChoice extends StatelessWidget {
  const SheetChoice({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.subtitle,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final Widget? subtitle;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 14),
      selected: selected,
      selectedTileColor: theme.colorScheme.primaryContainer,
      selectedColor: theme.colorScheme.onPrimaryContainer,
      leading: icon == null ? null : Icon(icon),
      title: Text(label, style: theme.textTheme.titleSmall),
      subtitle: subtitle,
      trailing: selected ? const Icon(Icons.check_rounded) : null,
      onTap: onTap,
    );
  }
}

class SheetDone extends StatelessWidget {
  const SheetDone({super.key});
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: () => Navigator.pop(context),
    child: Text(AppLocalizations.of(context).menuDone),
  );
}

class JournalAction extends StatelessWidget {
  const JournalAction(
    this.value,
    this.label,
    this.icon, {
    super.key,
    this.destructive = false,
  });
  final String value;
  final String label;
  final IconData icon;
  final bool destructive;
  @override
  Widget build(BuildContext context) {
    final color = destructive ? Theme.of(context).colorScheme.error : null;
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(label, style: TextStyle(color: color)),
      onTap: () => Navigator.pop(context, value),
    );
  }
}

/// Two equal, wrapping segments with full-width tap targets.
class JournalSegments extends StatelessWidget {
  const JournalSegments({
    super.key,
    required this.labels,
    required this.second,
    required this.onChanged,
    this.keys,
  });
  final (String, String) labels;
  final (Key, Key)? keys;
  final bool second;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) => JournalSegmentBar<bool>(
    labels: {false: labels.$1, true: labels.$2},
    keys: {false: keys?.$1, true: keys?.$2},
    selected: second,
    onChanged: onChanged,
  );
}

class JournalSegmentBar<T> extends StatelessWidget {
  const JournalSegmentBar({
    super.key,
    required this.labels,
    required this.selected,
    required this.onChanged,
    this.keys = const {},
  });

  final Map<T, String> labels;
  final Map<T, Key?> keys;
  final T selected;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.surfaceContainer,
      borderRadius: BorderRadius.circular(30),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Row(
          children: [
            for (final option in labels.keys)
              Expanded(
                child: Semantics(
                  key: keys[option],
                  selected: option == selected,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: option == selected
                          ? c.surfaceContainerLowest
                          : Colors.transparent,
                      foregroundColor: option == selected
                          ? c.primary
                          : c.onSurfaceVariant,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 10,
                      ),
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: () => onChanged(option),
                    child: Text(labels[option]!, textAlign: TextAlign.center),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

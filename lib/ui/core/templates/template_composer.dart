import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/templates/template_tag_picker.dart';
import 'package:holybeans/ui/core/templates/template_text_controller.dart';

/// Keeps the same selection, undo stack and editing actions while each
/// destination arranges its own preview and any extra panels.
class TemplateComposer extends StatefulWidget {
  const TemplateComposer({
    super.key,
    required this.controller,
    required this.fields,
    required this.fieldKey,
    required this.label,
    required this.help,
    required this.showTags,
    required this.keyboardOpen,
    required this.onToggleTags,
    required this.onChanged,
    required this.builder,
    this.enabled = true,
    this.extraAction,
    this.previewScroll,
  });

  final TemplateTextController controller;
  final TemplateFields fields;
  final Key fieldKey;
  final String label;
  final String help;
  final bool showTags;
  final bool keyboardOpen;
  final ValueChanged<bool> onToggleTags;
  final VoidCallback onChanged;
  final bool enabled;
  final Widget? extraAction;
  final ScrollController? previewScroll;
  final Widget Function(Widget field, Widget toolbar, Widget? picker) builder;

  @override
  State<TemplateComposer> createState() => _TemplateComposerState();
}

class _TemplateComposerState extends State<TemplateComposer> {
  final undo = UndoHistoryController();
  final searchFocus = FocusNode();
  final bodyFocus = FocusNode();
  final bodyScroll = ScrollController();
  TemplateTextController get body => widget.controller;

  @override
  void dispose() {
    undo.dispose();
    searchFocus.dispose();
    bodyFocus.dispose();
    bodyScroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: searchFocus,
      builder: (context, _) {
        final tags =
            widget.showTags && (!widget.keyboardOpen || searchFocus.hasFocus);
        final keyboardCompact = tags && widget.keyboardOpen;
        return widget.builder(
          TextField(
            key: widget.fieldKey,
            controller: body,
            focusNode: bodyFocus,
            scrollController: bodyScroll,
            undoController: undo,
            enabled: widget.enabled,
            onChanged: (_) => widget.onChanged(),
            expands: true,
            maxLines: null,
            maxLength: 8000,
            textAlignVertical: TextAlignVertical.top,
            decoration: InputDecoration(
              labelText: widget.label,
              isDense: keyboardCompact,
              alignLabelWithHint: true,
              counterText: '',
            ),
          ),
          _toolbar(s, tags),
          tags
              ? IgnorePointer(
                  ignoring: !widget.enabled,
                  child: TemplateTagPicker(
                    fields: widget.fields,
                    focus: searchFocus,
                    onInsert: (tag) => _edit(body.insertTag(tag)),
                  ),
                )
              : null,
        );
      },
    );
  }

  void _edit(bool applied) {
    if (!applied) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppLocalizations.of(context).shareTemplateLimit),
        ),
      );
      return;
    }
    if (searchFocus.hasFocus) searchFocus.unfocus();
    widget.onChanged();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !bodyScroll.hasClients) return;
      if (body.selection.end == body.text.length) {
        bodyScroll.jumpTo(bodyScroll.position.maxScrollExtent);
        final previewScroll = widget.previewScroll;
        if (previewScroll != null && previewScroll.hasClients) {
          previewScroll.jumpTo(previewScroll.position.maxScrollExtent);
        }
      }
    });
  }

  Widget _toolbar(AppLocalizations s, bool tags) {
    return TextFieldTapRegion(
      child: IgnorePointer(
        ignoring: !widget.enabled,
        child: SizedBox(
          height: 52,
          child: ListenableBuilder(
            listenable: Listenable.merge([body, bodyFocus]),
            builder: (context, _) {
              final prefix = body.partialTag?.toLowerCase();
              final matches = prefix == null
                  ? <String>[]
                  : widget.fields.names.keys
                        .where((tag) => tag.startsWith(prefix))
                        .toList();
              if (matches.isNotEmpty && bodyFocus.hasFocus) {
                return ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final key in matches)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ActionChip(
                          key: ValueKey('complete-$key'),
                          label: Text('<$key>'),
                          tooltip: widget.fields.names[key],
                          onPressed: () => _edit(body.insertTag(key)),
                        ),
                      ),
                  ],
                );
              }
              return _actions(s, tags);
            },
          ),
        ),
      ),
    );
  }

  Widget _actions(AppLocalizations s, bool tags) {
    return Row(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              void toggle() {
                FocusScope.of(context).unfocus();
                widget.onToggleTags(!tags);
              }

              if (box.maxWidth < MediaQuery.textScalerOf(context).scale(86)) {
                return Align(
                  alignment: Alignment.centerLeft,
                  child: IconButton(
                    key: const ValueKey('template-tags'),
                    tooltip: widget.fields.insertLabel,
                    isSelected: tags,
                    icon: const Icon(Icons.sell_outlined),
                    onPressed: toggle,
                  ),
                );
              }
              return Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('template-tags'),
                  icon: Icon(tags ? Icons.keyboard_arrow_down : Icons.add),
                  label: Text(
                    widget.fields.insertLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onPressed: toggle,
                ),
              );
            },
          ),
        ),
        ?widget.extraAction,
        PopupMenuButton<String>(
          tooltip: s.shareTemplateFormat,
          icon: const Icon(Icons.text_format),
          onSelected: (marker) {
            final typing = body.selection.isCollapsed;
            final applied = body.format(marker);
            _edit(applied);
            if (typing && applied) bodyFocus.requestFocus();
          },
          itemBuilder: (_) => [
            PopupMenuItem(
              value: '**',
              child: Text(
                s.shareTemplateBold,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
            PopupMenuItem(
              value: '*',
              child: Text(
                s.shareTemplateItalic,
                style: const TextStyle(fontStyle: FontStyle.italic),
              ),
            ),
            PopupMenuItem(
              value: '~~',
              child: Text(
                s.shareTemplateStrike,
                style: const TextStyle(decoration: TextDecoration.lineThrough),
              ),
            ),
          ],
        ),
        ValueListenableBuilder(
          valueListenable: undo,
          builder: (context, state, _) => IconButton(
            tooltip: s.undo,
            icon: const Icon(Icons.undo),
            onPressed: state.canUndo ? undo.undo : null,
          ),
        ),
        IconButton(
          tooltip: s.shareTemplateHelpTitle,
          icon: const Icon(Icons.help_outline),
          onPressed: () => showTemplateDetails(
            context,
            s.shareTemplateHelpTitle,
            Text(widget.help),
          ),
        ),
      ],
    );
  }
}

Future<void> showTemplateDetails(
  BuildContext context,
  String title,
  Widget content,
) => showDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    scrollable: true,
    content: content,
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(MaterialLocalizations.of(context).closeButtonLabel),
      ),
    ],
  ),
);

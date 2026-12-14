import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/brews/share_template_tags.dart';
import 'package:holybeans/ui/brews/share_template_values.dart';
import 'package:holybeans/ui/brews/template_text_controller.dart';
import 'package:holybeans/ui/core/form_exit_guard.dart';
import 'package:holybeans/ui/core/share_markdown_text.dart';
import 'package:uuid/uuid.dart';

class ShareTemplateEditor extends StatefulWidget {
  const ShareTemplateEditor({
    super.key,
    required this.style,
    required this.onSave,
    this.existing,
    this.values,
    this.importing = false,
  });

  final bool importing;
  final ShareTemplateStyle style;
  final Future<void> Function(ShareTemplate) onSave;
  final ShareTemplate? existing;
  final Map<String, String>? values;

  Future<ShareTemplate?> open(BuildContext context) => Navigator.of(context)
      .push(
        MaterialPageRoute<ShareTemplate>(
          fullscreenDialog: true,
          builder: (_) => this,
        ),
      );

  @override
  State<ShareTemplateEditor> createState() => _ShareTemplateEditorState();
}

class _ShareTemplateEditorState extends State<ShareTemplateEditor> {
  late final name = TextEditingController(text: widget.existing?.name ?? '');
  late final initialBody =
      widget.existing?.body ??
      (widget.style == ShareTemplateStyle.espresso
          ? AppLocalizations.of(context).shareTemplateExampleEspresso
          : AppLocalizations.of(context).shareTemplateExampleFilter);
  late final body = TemplateTextController(initialBody);
  final undo = UndoHistoryController();
  final searchFocus = FocusNode();
  final bodyFocus = FocusNode();
  final bodyScroll = ScrollController();
  final previewScroll = ScrollController();
  bool showTags = true;
  bool saving = false;
  String? error;

  @override
  void dispose() {
    name.dispose();
    body.dispose();
    undo.dispose();
    searchFocus.dispose();
    bodyFocus.dispose();
    bodyScroll.dispose();
    previewScroll.dispose();
    super.dispose();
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
    _clearError();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !bodyScroll.hasClients) return;
      if (body.selection.end == body.text.length) {
        bodyScroll.jumpTo(bodyScroll.position.maxScrollExtent);
        if (previewScroll.hasClients) {
          previewScroll.jumpTo(previewScroll.position.maxScrollExtent);
        }
      }
    });
  }

  Future<void> _save(BuildContext context) async {
    final s = AppLocalizations.of(context);
    if (saving) return;
    if (name.text.trim().isEmpty ||
        name.text.trim().length > 80 ||
        body.text.trim().isEmpty ||
        body.text.length > 8000 ||
        TemplateEngine.unknownTags(body.text).isNotEmpty) {
      setState(() => error = s.shareTemplateInvalid);
      return;
    }
    final template = ShareTemplate(
      id: widget.existing?.id ?? const Uuid().v4(),
      name: name.text.trim(),
      style: widget.style,
      body: body.text,
    );
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.onSave(template);
      if (context.mounted) FormExitGuard.complete(context, template);
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          saving = false;
          error = s.shareTemplateFailed;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final values = widget.values ?? sampleShareTemplateValues(s, widget.style);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;

    final style = widget.style == ShareTemplateStyle.espresso
        ? s.styleEspresso
        : s.styleFilter;
    return FormExitGuard(
      discardMessage: s.discardFields,
      hasChanges: () =>
          name.text != (widget.existing?.name ?? '') ||
          body.text != initialBody,
      busy: () => saving,
      child: Builder(
        builder: (context) => Scaffold(
          appBar: AppBar(
            leading: IconButton(
              tooltip: s.cancel,
              onPressed: saving ? null : () => FormExitGuard.cancel(context),
              icon: const Icon(Icons.close),
            ),
            titleSpacing: 0,
            toolbarHeight: MediaQuery.textScalerOf(context).scale(20) + 42,
            title: TextField(
              key: const ValueKey('template-name'),
              controller: name,
              onChanged: (_) => _clearError(),
              enabled: !saving,
              textInputAction: TextInputAction.next,
              maxLength: 80,
              style: Theme.of(context).textTheme.titleMedium,
              decoration: InputDecoration(
                labelText: widget.importing
                    ? s.shareTemplateImportReview
                    : style,
                floatingLabelBehavior: FloatingLabelBehavior.always,
                hintText: s.shareTemplateName,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                isDense: true,
                contentPadding: const EdgeInsets.only(top: 4, right: 8),
                counterText: '',
              ),
            ),
            actions: [
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: FilledButton(
                  onPressed: saving ? null : () => _save(context),
                  child: Text(s.save),
                ),
              ),
            ],
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: ListenableBuilder(
                    listenable: searchFocus,
                    builder: (context, _) => LayoutBuilder(
                      builder: (context, box) =>
                          _workspace(s, values, style, keyboard, box.maxHeight),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _clearError() {
    if (error != null) setState(() => error = null);
  }

  Widget _workspace(
    AppLocalizations s,
    Map<String, String> values,
    String style,
    bool keyboard,
    double height,
  ) {
    final tags = showTags && (!keyboard || searchFocus.hasFocus);
    final minHeight = tags ? 410.0 : 240.0;
    final compact = height < 510;
    return SingleChildScrollView(
      child: SizedBox(
        height: height.clamp(minHeight, double.infinity),
        child: Column(
          children: [
            if (widget.importing && !keyboard)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 78),
                child: SingleChildScrollView(
                  child: Text(
                    '$style · ${s.shareTemplateImportHint}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
              ),
            if (error != null)
              Text(
                error!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            const SizedBox(height: 8),
            Expanded(
              flex: tags ? 3 : 5,
              child: TextFormField(
                key: const ValueKey('template-body'),
                controller: body,
                focusNode: bodyFocus,
                scrollController: bodyScroll,
                undoController: undo,
                enabled: !saving,
                onChanged: (_) => _clearError(),
                expands: true,
                maxLines: null,
                maxLength: 8000,
                textAlignVertical: TextAlignVertical.top,
                decoration: InputDecoration(
                  labelText: s.shareTemplateBody,
                  alignLabelWithHint: true,
                  counterText: '',
                ),
              ),
            ),
            _toolbar(s, tags),
            Expanded(
              flex: tags ? 2 : 4,
              child: ValueListenableBuilder(
                valueListenable: body,
                builder: (context, value, _) => _Preview(
                  text: value.text,
                  values: values,
                  sample: widget.values == null,
                  compact: tags && compact,
                  scroll: previewScroll,
                ),
              ),
            ),
            SizedBox(height: compact ? 6 : 14),
            if (tags)
              Expanded(
                flex: compact ? 5 : 6,
                child: IgnorePointer(
                  ignoring: saving,
                  child: TemplateTagPicker(
                    values: values,
                    focus: searchFocus,
                    style: widget.style,
                    onInsert: (tag) => _edit(body.insertTag(tag)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _toolbar(AppLocalizations s, bool tags) {
    return TextFieldTapRegion(
      child: IgnorePointer(
        ignoring: saving,
        child: SizedBox(
          height: 52,
          child: ListenableBuilder(
            listenable: Listenable.merge([body, bodyFocus]),
            builder: (context, _) {
              final prefix = body.partialTag?.toLowerCase();
              final matches = prefix == null
                  ? <String>[]
                  : shareTemplateTags.keys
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
                          tooltip: templateTagLabel(s, key),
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
          child: Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const ValueKey('template-tags'),
              icon: Icon(tags ? Icons.keyboard_arrow_down : Icons.add),
              label: Text(
                s.shareTemplateTags,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              onPressed: () {
                FocusScope.of(context).unfocus();
                setState(() => showTags = !tags);
              },
            ),
          ),
        ),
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
          onPressed: () => _showDetails(
            context,
            s.shareTemplateHelpTitle,
            Text(s.shareTemplateHelp),
          ),
        ),
      ],
    );
  }
}

class _Preview extends StatelessWidget {
  const _Preview({
    required this.text,
    required this.values,
    required this.sample,
    required this.compact,
    required this.scroll,
  });
  final String text;
  final Map<String, String> values;
  final bool sample;
  final bool compact;
  final ScrollController scroll;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final unknown = TemplateEngine.unknownTags(text);
    final missing = TemplateEngine.missingTags(text, values);
    final title = sample ? s.shareTemplateSample : s.shareTemplatePreview;
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        shareMarkdownText(
          TemplateEngine.renderMarkdown(text, values),
          selectable: true,
          key: const ValueKey('template-preview'),
        ),
        if (unknown.isNotEmpty)
          Text(
            s.shareTemplateUnknown(unknown.map((t) => '<$t>').join(', ')),
            style: TextStyle(color: theme.colorScheme.error),
          ),
        if (missing.isNotEmpty)
          Text(
            missingTemplateMessage(s, missing, sample: sample),
            style: theme.textTheme.bodySmall,
          ),
      ],
    );
    return Card(
      key: const ValueKey('template-preview-card'),
      margin: EdgeInsets.zero,
      color: theme.colorScheme.surfaceContainerLow,
      child: Stack(
        children: [
          Positioned.fill(
            child: SingleChildScrollView(
              controller: scroll,
              padding: EdgeInsets.fromLTRB(
                14,
                compact ? 4 : 10,
                40,
                compact ? 4 : 12,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!compact)
                    Text(
                      title,
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (!compact) const SizedBox(height: 4),
                  content,
                ],
              ),
            ),
          ),
          Positioned(
            right: 0,
            top: 0,
            child: IconButton(
              tooltip: s.shareTemplateExpand,
              icon: const Icon(Icons.open_in_full, size: 18),
              onPressed: () => _showDetails(context, title, content),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showDetails(BuildContext context, String title, Widget content) =>
    showDialog<void>(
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

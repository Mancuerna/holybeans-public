import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/templates/template_composer.dart';
import 'package:holybeans/ui/core/templates/template_tag_picker.dart';
import 'package:holybeans/ui/core/templates/template_text_controller.dart';
import 'package:holybeans/ui/labels/label_renderer.dart';

enum LabelPanel { fields, image, source, paper, connection }

class LabelEditor extends StatelessWidget {
  const LabelEditor({
    super.key,
    required this.controller,
    required this.fields,
    required this.layout,
    required this.warning,
    required this.upsideDown,
    required this.onChanged,
    required this.keyboardOpen,
    required this.panel,
    required this.onPanel,
    required this.controls,
  });

  final TemplateTextController controller;
  final TemplateFields fields;
  final LabelLayout layout;
  final String? warning;
  final bool upsideDown;
  final VoidCallback onChanged;
  final bool keyboardOpen;
  final LabelPanel? panel;
  final ValueChanged<LabelPanel?> onPanel;
  final Widget? controls;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return TemplateComposer(
      // A template change must also start a new undo history.
      key: ObjectKey(controller),
      controller: controller,
      fields: fields,
      fieldKey: const ValueKey('label-body'),
      label: s.labelBody,
      help: s.labelEditorHelp,
      keyboardOpen: keyboardOpen,
      showTags: panel == LabelPanel.fields,
      onToggleTags: (open) => onPanel(open ? LabelPanel.fields : null),
      onChanged: onChanged,
      extraAction: IconButton(
        key: const ValueKey('label-image-panel'),
        tooltip: s.shareFormatImage,
        isSelected: panel == LabelPanel.image && !keyboardOpen,
        icon: const Icon(Icons.image_outlined),
        selectedIcon: const Icon(Icons.image),
        onPressed: () => onPanel(
          panel == LabelPanel.image && !keyboardOpen
              ? LabelPanel.fields
              : LabelPanel.image,
        ),
      ),
      builder: (field, toolbar, picker) => LayoutBuilder(
        builder: (context, box) {
          final wide = box.maxWidth >= 720;
          final lower = picker ?? (keyboardOpen ? null : controls);
          final minHeight = (wide ? 160.0 : 245.0) + (lower == null ? 0 : 190);
          final height = box.maxHeight.clamp(minHeight, double.infinity);
          final compact = height < 520;
          final preview = _PaperPreview(
            layout: layout,
            upsideDown: upsideDown,
            warning: warning,
          );
          return SingleChildScrollView(
            child: SizedBox(
              height: height,
              child: Column(
                children: [
                  Expanded(
                    flex: lower == null
                        ? 1
                        : wide
                        ? 4
                        : 6,
                    child: Flex(
                      direction: wide ? Axis.horizontal : Axis.vertical,
                      children: [
                        Expanded(
                          flex: wide
                              ? 1
                              : compact
                              ? 4
                              : 5,
                          child: preview,
                        ),
                        SizedBox(width: wide ? 24 : 0, height: wide ? 0 : 12),
                        Expanded(
                          flex: wide
                              ? 1
                              : compact
                              ? 5
                              : 4,
                          child: field,
                        ),
                      ],
                    ),
                  ),
                  toolbar,
                  if (lower != null)
                    Expanded(flex: compact ? 6 : 5, child: lower),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _PaperPreview extends StatelessWidget {
  const _PaperPreview({
    required this.layout,
    required this.upsideDown,
    required this.warning,
  });
  final LabelLayout layout;
  final bool upsideDown;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    void expand() => showDialog<void>(
      context: context,
      builder: (context) => Dialog.fullscreen(
        child: Scaffold(
          appBar: AppBar(
            leading: const CloseButton(),
            title: Text('${s.labelPreview} · ${layout.paper.label}'),
          ),
          body: SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: InteractiveViewer(
                    maxScale: 8,
                    child: Center(
                      child: LabelPreview(
                        layout: layout,
                        upsideDown: upsideDown,
                      ),
                    ),
                  ),
                ),
                if (warning != null)
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Text(warning!),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    return Column(
      children: [
        Expanded(
          child: Material(
            color: theme.colorScheme.surfaceContainerLow,
            borderRadius: BorderRadius.circular(14),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: const ValueKey('label-expand'),
              onTap: expand,
              child: Row(
                children: [
                  Expanded(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: 420,
                          maxHeight: 280,
                        ),
                        child: LabelPreview(
                          key: const ValueKey('label-preview'),
                          layout: layout,
                          upsideDown: upsideDown,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Tooltip(
                      message: s.shareTemplateExpand,
                      child: const Icon(Icons.open_in_full, size: 18),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (warning != null)
          InkWell(
            onTap: expand,
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 18,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    warning!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

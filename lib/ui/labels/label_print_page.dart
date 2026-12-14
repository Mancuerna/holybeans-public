import 'dart:async';

import 'package:flutter/material.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/preferences/label_output_preferences.dart';
import 'package:holybeans/data/preferences/share_template_settings.dart';
import 'package:holybeans/data/services/label_printer.dart';
import 'package:holybeans/domain/label_template.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/core/form_exit_guard.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/core/templates/template_text_controller.dart';
import 'package:holybeans/ui/labels/label_editor.dart';
import 'package:holybeans/ui/labels/label_graphic_controller.dart';
import 'package:holybeans/ui/labels/label_output_settings.dart';
import 'package:holybeans/ui/labels/label_printer_controls.dart';
import 'package:holybeans/ui/labels/label_renderer.dart';
import 'package:holybeans/ui/labels/label_values.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

class LabelPrintPage extends StatefulWidget {
  const LabelPrintPage({
    super.key,
    required this.coffee,
    required this.components,
    required this.lots,
    required this.portions,
    required this.templates,
    required this.settings,
    required this.printer,
    this.initialPortion,
    this.defaults = const {},
    this.otherPrinters = const [],
    this.outputPreferences,
  });
  final Coffee coffee;
  final List<CoffeeComponent> components;
  final List<CoffeeLot> lots;
  final List<FrozenPortion> portions;
  final FrozenPortion? initialPortion;
  final List<LabelTemplate> templates;
  final Map<LabelKind, String> defaults;
  final ShareTemplateSettings settings;
  final LabelPrinter printer;
  final List<LabelPrinter> otherPrinters;
  final LabelOutputPreferences? outputPreferences;

  @override
  State<LabelPrintPage> createState() => _LabelPrintPageState();
}

class _LabelPrintPageState extends State<LabelPrintPage> {
  late TemplateTextController body;
  LabelPanel? panel = LabelPanel.fields;
  late List<LabelTemplate> templates = [...widget.templates];
  late final defaults = {...widget.defaults};
  LabelKind kind = LabelKind.coffee;
  late LabelPrinter printer = widget.printer;
  late LabelPaper paper = printer.model.defaultPaper;
  final graphic = LabelGraphicController();
  String? cleanGraphic;
  LabelImageOptions imageOptions = const LabelImageOptions();
  LabelImageOptions cleanImageOptions = const LabelImageOptions();
  LabelLayout? _cachedLayout;
  bool get dirty =>
      body.text != cleanBody ||
      graphic.data != cleanGraphic ||
      imageOptions != cleanImageOptions;
  CoffeeLot? lot;
  FrozenPortion? portion;
  String? selectedTemplate;
  String? cleanBody;
  String? feedback;
  bool error = false;
  bool busy = false;
  bool stoppingPrint = false;
  bool upsideDown = false;
  int copies = 1;
  final kindField = GlobalKey<FormFieldState<LabelKind>>();
  final templateField = GlobalKey<FormFieldState<String>>();

  @override
  void initState() {
    super.initState();
    graphic.addListener(_graphicChanged);
    final preferences = widget.outputPreferences;
    printer = [widget.printer, ...widget.otherPrinters].firstWhere(
      (candidate) => candidate.model == preferences?.model,
      orElse: () => widget.printer,
    );
    paper = preferences?.paperFor(printer.model) ?? printer.model.defaultPaper;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_connectAutomatically(printer));
    });
    if (widget.initialPortion != null) kind = LabelKind.frozen;
    _selectSource(widget.initialPortion);
    if (widget.lots.length > 1 && lot == null) panel = LabelPanel.source;
  }

  void _selectSource(FrozenPortion? selected) {
    portion = selected;
    lot = selected == null
        ? widget.lots.where((l) => l.archivedAtMs == null).singleOrNull ??
              widget.lots.singleOrNull
        : widget.lots.firstWhere((l) => l.id == selected.lotId);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (cleanBody == null) _loadDefault();
  }

  void _graphicChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _connectAutomatically(LabelPrinter target) async {
    if (target.name == null || target.connected) return;
    try {
      await target.connect(automatic: true);
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted && identical(printer, target)) {
        setState(() {
          feedback = AppLocalizations.of(context).labelConnectionFailed;
          error = true;
        });
      }
    }
  }

  Future<void> _changePrinter(LabelPrinter next) async {
    if (busy || next == printer) return;
    setState(() => busy = true);
    try {
      await printer.stopSearch();
      await printer.disconnect();
      if (!mounted) return;
      setState(() {
        printer = next;
        paper =
            widget.outputPreferences?.paperFor(next.model) ??
            next.model.defaultPaper;
        feedback = null;
      });
      await _rememberOutput();
      if (mounted) unawaited(_connectAutomatically(next));
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          feedback = AppLocalizations.of(context).labelConnectionFailed;
          error = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _rememberOutput() async {
    try {
      await widget.outputPreferences?.remember(paper);
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          feedback = AppLocalizations.of(context).labelOutputSaveFailed;
          error = true;
        });
      }
    }
  }

  Future<void> _changePaper(LabelPaper value) async {
    if (busy || paper == value) return;
    setState(() {
      paper = value;
      busy = true;
      feedback = null;
    });
    await _rememberOutput();
    if (mounted) setState(() => busy = false);
  }

  void _loadDefault() {
    final chosen = templates
        .where((t) => t.kind == kind && t.id == defaults[kind])
        .firstOrNull;
    _loadTemplate(chosen);
  }

  void _loadTemplate(LabelTemplate? chosen) {
    final s = AppLocalizations.of(context);
    if (cleanBody != null) body.dispose();
    final coffee = kind == LabelKind.coffee;
    final text =
        chosen?.body ?? (coffee ? s.labelCoffeeBody : s.labelFrozenBody);
    body = TemplateTextController(
      text,
      allowedTags: coffee ? coffeeLabelTags : frozenLabelTags,
    );
    selectedTemplate = chosen?.id;
    cleanBody = text;
    cleanGraphic = chosen?.imagePng;
    imageOptions = cleanImageOptions =
        chosen?.effectiveImageOptions ?? const LabelImageOptions();
    feedback = null;
    graphic.load(cleanGraphic);
  }

  Future<void> _setDefault() async {
    if (busy || dirty) return;
    setState(() => busy = true);
    try {
      await widget.settings.selectLabel(kind, selectedTemplate);
      if (!mounted) return;
      setState(() {
        defaults.remove(kind);
        if (selectedTemplate case final id?) defaults[kind] = id;
        feedback = null;
      });
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          feedback = AppLocalizations.of(context).labelSaveFailed;
          error = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  void dispose() {
    body.dispose();
    graphic.dispose();
    super.dispose();
  }

  LabelTemplate get template => LabelTemplate(
    id: selectedTemplate ?? 'draft',
    name: 'draft',
    kind: kind,
    body: body.text,
    imagePng: graphic.data,
    imageOptions: imageOptions,
  );

  void _showPanel(LabelPanel? next) {
    FocusScope.of(context).unfocus();
    setState(() => panel = next);
  }

  void _togglePanel(LabelPanel next) => _showPanel(
    panel == next && MediaQuery.viewInsetsOf(context).bottom == 0
        ? LabelPanel.fields
        : next,
  );

  Future<bool> _allowReplace() async {
    if (!dirty) return true;
    final s = AppLocalizations.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.discardChangesTitle),
        content: Text(s.discardFields),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.keepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.discardChanges),
          ),
        ],
      ),
    );
    return mounted && discard == true;
  }

  Future<void> _changeKind(LabelKind? value) async {
    if (busy || value == null || value == kind) return;
    final replace = await _allowReplace();
    if (!mounted) return;
    setState(() {
      if (replace) {
        kind = value;
        _selectSource(null);
        _loadDefault();
        templateField.currentState?.didChange(selectedTemplate ?? '');
      }
      kindField.currentState?.didChange(kind);
    });
  }

  Future<void> _changeTemplate(String? id) async {
    if (busy || id == null || id == (selectedTemplate ?? '')) return;
    final replace = await _allowReplace();
    if (!mounted) return;
    setState(() {
      if (replace) {
        if (id.isEmpty) {
          _loadTemplate(null);
        } else {
          _loadTemplate(templates.firstWhere((t) => t.id == id));
        }
      }
      templateField.currentState?.didChange(selectedTemplate ?? '');
    });
  }

  Future<void> _save() async {
    if (busy) return;
    final s = AppLocalizations.of(context);
    final previous = templates
        .where((t) => t.id == selectedTemplate)
        .firstOrNull;
    final name = await showDialog<String>(
      context: context,
      builder: (_) => LabelTemplateNameDialog(initial: previous?.name ?? ''),
    );
    if (name == null || !mounted) return;
    final saved = LabelTemplate(
      id: previous?.id ?? const Uuid().v4(),
      name: name,
      kind: kind,
      body: body.text,
      imagePng: graphic.data,
      imageOptions: imageOptions,
    );
    setState(() => busy = true);
    try {
      await widget.settings.saveLabelTemplate(saved);
      if (!mounted) return;
      setState(() {
        templates = [...templates.where((t) => t.id != saved.id), saved];
        selectedTemplate = saved.id;
        templateField.currentState?.didChange(saved.id);
        cleanBody = saved.body;
        cleanGraphic = saved.imagePng;
        cleanImageOptions = saved.effectiveImageOptions;
        feedback = s.labelTemplateSaved;
        error = false;
      });
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          feedback = s.labelSaveFailed;
          error = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _delete() async {
    if (busy || selectedTemplate == null) return;
    final s = AppLocalizations.of(context);
    final id = selectedTemplate!;
    final accepted = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.labelTemplateDelete),
        content: Text(templates.firstWhere((t) => t.id == id).name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.delete),
          ),
        ],
      ),
    );
    if (accepted != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.settings.deleteLabelTemplate(id);
      if (mounted) {
        setState(() {
          templates.removeWhere((t) => t.id == id);
          defaults.removeWhere((_, value) => value == id);
          _loadDefault();
          templateField.currentState?.didChange(selectedTemplate ?? '');
          feedback = null;
        });
      }
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          feedback = s.labelSaveFailed;
          error = true;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _output(LabelLayout layout, {required bool print}) async {
    if (busy || !layout.fitsPaper) return;
    final s = AppLocalizations.of(context);
    setState(() {
      busy = true;
      stoppingPrint = false;
      feedback = null;
    });
    FocusScope.of(context).unfocus();
    try {
      final bitmap = await layout.rasterize(upsideDown: upsideDown);
      if (!mounted) return;
      if (print) {
        await printer.printLabel(bitmap.pixels, paper, copies: copies);
        if (mounted) {
          setState(() {
            feedback = stoppingPrint
                ? s.labelPrintCancelled
                : printer.model == LabelPrinterModel.typonosPm240
                ? s.labelSent
                : s.labelPrinted;
            error = false;
          });
        }
      } else {
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile.fromData(bitmap.png, mimeType: 'image/png')],
            fileNameOverrides: ['holybeans-label.png'],
          ),
        );
      }
    } catch (problem, stack) {
      reportError(problem, stack);
      if (mounted) {
        setState(() {
          feedback = stoppingPrint
              ? s.labelPrintCancelled
              : print
              ? s.labelPrintFailed
              : s.labelExportFailed;
          error = !stoppingPrint;
        });
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final current = template;
    final values = coffeeLabelValues(
      strings: s,
      coffee: widget.coffee,
      components: widget.components,
      lot: lot,
      portion: portion,
    );
    final unknown = TemplateEngine.unknownTags(
      body.text,
      allowedTags: current.allowedTags,
    );
    final missing = TemplateEngine.missingTags(
      body.text,
      values,
      allowedTags: current.allowedTags,
    );
    final rendered = current.render(values);
    final cached = _cachedLayout;
    final layout =
        cached != null &&
            cached.markdown == rendered &&
            cached.paper == paper &&
            identical(cached.graphic, graphic.image) &&
            cached.imageOptions == imageOptions
        ? cached
        : (_cachedLayout = LabelLayout(
            rendered,
            paper,
            graphic: graphic.image,
            imageOptions: imageOptions,
          ));
    final sourceReady = kind == LabelKind.frozen
        ? portion != null
        : widget.lots.isEmpty || lot != null;
    final fields = labelTemplateFields(s, kind, values);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final locked = busy || graphic.loading;
    final canSave =
        !locked &&
        !graphic.failed &&
        unknown.isEmpty &&
        (body.text.trim().isNotEmpty || graphic.image != null) &&
        body.text.length <= 8000;
    final valid = canSave && sourceReady && layout.fitsPaper;
    final warning = switch (kind) {
      _ when graphic.failed => s.labelImageFailed,
      _ when unknown.isNotEmpty => s.shareTemplateUnknown(
        unknown.map((tag) => '<$tag>').join(', '),
      ),
      _ when !layout.fitsPaper && body.text.trim().isNotEmpty =>
        s.labelOverflow,
      LabelKind.frozen when portion == null =>
        widget.portions.isEmpty ? s.labelNoPortions : s.labelChoosePortion,
      _ when !sourceReady => s.labelChooseLot,
      _ when missing.isNotEmpty => s.labelMissingFields(
        missing.map((key) => fields.names[key]!).join(', '),
      ),
      _ => null,
    };
    final name =
        templates.where((t) => t.id == selectedTemplate).firstOrNull?.name ??
        s.labelDefault;
    return FormExitGuard(
      discardMessage: s.discardFields,
      hasChanges: () => dirty,
      busy: () => busy || graphic.loading,
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: 0,
          title: TextButton(
            key: const ValueKey('label-source-panel'),
            onPressed: locked ? null : () => _togglePanel(LabelPanel.source),
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                key: const ValueKey('label-template-save'),
                onPressed: canSave ? _save : null,
                child: Text(s.save),
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          top: false,
          child: LabelTransferControls(
            printer: printer,
            busy: busy,
            stopping: stoppingPrint,
            onDisconnect: () {
              setState(() => stoppingPrint = true);
              unawaited(printer.disconnect());
            },
          ),
        ),
        body: SafeArea(
          top: false,
          child: AbsorbPointer(
            absorbing: locked,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: Column(
                    children: [
                      if (!keyboard)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Flexible(
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                  ),
                                ),
                                onPressed: () =>
                                    _togglePanel(LabelPanel.source),
                                icon: Icon(
                                  kind == LabelKind.coffee
                                      ? Icons.coffee_outlined
                                      : Icons.ac_unit,
                                ),
                                label: Text(
                                  kind == LabelKind.coffee
                                      ? s.labelCoffee
                                      : portion?.label ?? s.frozen,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            Flexible(
                              flex: 2,
                              child: Tooltip(
                                message: s.labelSetup,
                                child: TextButton.icon(
                                  key: const ValueKey('label-setup'),
                                  icon: const Icon(Icons.tune),
                                  onPressed: () =>
                                      _togglePanel(LabelPanel.paper),
                                  label: Text(
                                    '${printer.model.label} · ${paper.label}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      Expanded(
                        key: const ValueKey('label-workspace'),
                        child: LabelEditor(
                          controller: body,
                          layout: layout,
                          fields: fields,
                          warning: warning,
                          upsideDown: upsideDown,
                          keyboardOpen: keyboard,
                          onChanged: () => setState(() => feedback = null),
                          panel: panel,
                          onPanel: _showPanel,
                          controls: _controls(s),
                        ),
                      ),
                      if (feedback case final message?)
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 64),
                          child: SingleChildScrollView(
                            child: Text(
                              message,
                              key: const ValueKey('label-feedback'),
                              style: TextStyle(
                                color: error
                                    ? Theme.of(context).colorScheme.error
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      if (locked) const LinearProgressIndicator(),
                      if (!keyboard) _outputActions(s, layout, valid),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _outputActions(AppLocalizations s, LabelLayout layout, bool valid) =>
      ListenableBuilder(
        listenable: printer,
        builder: (context, _) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Tooltip(
                message: s.labelExport,
                child: OutlinedButton(
                  key: const ValueKey('label-export'),
                  onPressed: valid && !busy
                      ? () => _output(layout, print: false)
                      : null,
                  child: const Icon(Icons.ios_share),
                ),
              ),
              const SizedBox(width: 8),
              _connectionButton(s),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton.icon(
                  key: const ValueKey('label-print'),
                  onPressed: valid && !busy && printer.connected
                      ? () => _output(layout, print: true)
                      : null,
                  icon: const Icon(Icons.print_outlined),
                  label: Text(
                    busy && printer.printing
                        ? s.labelPrinting
                        : copies > 1
                        ? '${s.labelPrintAction} ×$copies'
                        : s.labelPrintAction,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  Widget _connectionButton(AppLocalizations s) {
    const key = ValueKey('label-connection');
    final icon = Icon(
      printer.connected ? Icons.bluetooth_connected : Icons.bluetooth,
    );
    void open() => _togglePanel(LabelPanel.connection);
    if (MediaQuery.sizeOf(context).width <
        MediaQuery.textScalerOf(context).scale(370)) {
      return IconButton(
        key: key,
        tooltip: s.labelConnection,
        icon: icon,
        onPressed: open,
      );
    }
    return Tooltip(
      message: s.labelConnection,
      child: TextButton.icon(
        key: key,
        icon: icon,
        onPressed: open,
        label: Text(s.labelPrinter),
      ),
    );
  }

  Widget? _controls(AppLocalizations s) {
    final child = switch (panel) {
      LabelPanel.source => _sourceAndTemplates(s),
      LabelPanel.paper => LabelOutputSettings(
        printers: [widget.printer, ...widget.otherPrinters],
        printer: printer,
        paper: paper,
        onPrinter: _changePrinter,
        onPaper: _changePaper,
      ),
      LabelPanel.image => LabelGraphicControls(
        graphic: graphic,
        options: imageOptions,
        onOptions: (value) => setState(() {
          imageOptions = value;
          feedback = null;
        }),
      ),
      LabelPanel.connection => Column(
        children: [
          LabelPrinterControls(printer: printer),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: Text(s.labelRotate),
            value: upsideDown,
            onChanged: (value) => setState(() => upsideDown = value),
          ),
          DropdownButtonFormField<int>(
            initialValue: copies,
            decoration: InputDecoration(labelText: s.labelCopies),
            items: [
              for (var n = 1; n <= 10; n++)
                DropdownMenuItem(value: n, child: Text('$n')),
            ],
            onChanged: (value) {
              if (value != null) setState(() => copies = value);
            },
          ),
        ],
      ),
      LabelPanel.fields || null => null,
    };
    if (child == null) return null;
    return SingleChildScrollView(
      key: ValueKey(panel),
      primary: false,
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: child,
    );
  }

  String _sourceDate(String? value, String fallback) {
    final date = DateTime.tryParse(value ?? '');
    return date == null
        ? value ?? fallback
        : formatRegionalDate(date, regionalLocale);
  }

  Widget _sourceFields(AppLocalizations s) => Column(
    children: [
      DropdownButtonFormField<LabelKind>(
        key: kindField,
        isExpanded: true,
        initialValue: kind,
        decoration: InputDecoration(labelText: s.labelKind),
        items: [
          DropdownMenuItem(value: LabelKind.coffee, child: Text(s.labelCoffee)),
          DropdownMenuItem(
            value: LabelKind.frozen,
            child: Text(
              s.labelFrozen,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
        onChanged: _changeKind,
      ),
      const SizedBox(height: 12),
      if (kind == LabelKind.coffee && widget.lots.length > 1)
        DropdownButtonFormField<String>(
          key: ValueKey('label-lot-${kind.name}'),
          initialValue: lot?.id,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: s.labelLot,
            helperText: lot == null ? s.labelChooseLot : null,
          ),
          items: [
            for (final item in widget.lots)
              DropdownMenuItem(value: item.id, child: Text(bagLabel(item, s))),
          ],
          onChanged: (id) =>
              setState(() => lot = widget.lots.firstWhere((l) => l.id == id)),
        ),
      if (kind == LabelKind.frozen && widget.portions.isEmpty)
        Text(s.labelNoPortions),
      if (kind == LabelKind.frozen && widget.portions.isNotEmpty)
        DropdownButtonFormField<String>(
          key: const ValueKey('label-portion'),
          initialValue: portion?.id,
          isExpanded: true,
          decoration: InputDecoration(
            labelText: s.labelFrozen,
            helperText: s.labelChoosePortion,
          ),
          items: [
            for (final item in widget.portions)
              DropdownMenuItem(
                value: item.id,
                child: Text(
                  '${item.label} · ${_sourceDate(item.frozenDate, s.labelNoDate)}',
                ),
              ),
          ],
          onChanged: (id) => setState(() {
            _selectSource(widget.portions.firstWhere((p) => p.id == id));
          }),
        ),
    ],
  );

  Widget _sourceAndTemplates(AppLocalizations s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(widget.coffee.name, style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 12),
      _sourceFields(s),
      const SizedBox(height: 12),
      DropdownButtonFormField<String>(
        key: templateField,
        initialValue: selectedTemplate ?? '',
        isExpanded: true,
        decoration: InputDecoration(labelText: s.labelTemplate),
        items: [
          DropdownMenuItem(value: '', child: Text(s.labelDefault)),
          for (final t in templates.where((t) => t.kind == kind))
            DropdownMenuItem(value: t.id, child: Text(t.name)),
        ],
        onChanged: _changeTemplate,
      ),
      const SizedBox(height: 12),
      Wrap(
        spacing: 8,
        children: [
          TextButton.icon(
            key: const ValueKey('label-template-default'),
            onPressed: busy || dirty || defaults[kind] == selectedTemplate
                ? null
                : _setDefault,
            icon: Icon(
              defaults[kind] == selectedTemplate
                  ? Icons.star
                  : Icons.star_border,
            ),
            label: Text(
              defaults[kind] == selectedTemplate
                  ? s.labelTemplateIsDefault
                  : s.labelTemplateUseDefault,
            ),
          ),
          if (selectedTemplate != null)
            TextButton.icon(
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline),
              label: Text(s.labelTemplateDelete),
            ),
        ],
      ),
    ],
  );
}

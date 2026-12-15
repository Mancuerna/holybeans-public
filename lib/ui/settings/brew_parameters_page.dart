import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/brew_parameter_labels.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';

enum _Mode {
  show,
  share,
  repeat;

  bool includes(BrewParameter field) => switch (this) {
    show => field.canHide,
    share => field.canShare,
    repeat => repeatableParameters.contains(field),
  };
}

class BrewParametersPage extends StatefulWidget {
  const BrewParametersPage({super.key, required this.settings});

  final BrewParameterSettings settings;

  @override
  State<BrewParametersPage> createState() => _BrewParametersPageState();
}

class _BrewParametersPageState extends State<BrewParametersPage> {
  _Mode mode = _Mode.show;
  late Stream<Set<BrewParameter>> fields;

  @override
  void initState() {
    super.initState();
    _watchSettings();
  }

  @override
  void didUpdateWidget(covariant BrewParametersPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings != widget.settings) _watchSettings();
  }

  void _watchSettings() {
    fields = switch (mode) {
      _Mode.show => widget.settings.watchHidden(),
      _Mode.share => widget.settings.watchShared(),
      _Mode.repeat => widget.settings.watchRepeated(),
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.brewParameters)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: JournalSegmentBar<_Mode>(
              labels: {
                _Mode.show: s.parameterShow,
                _Mode.share: s.parameterShare,
                _Mode.repeat: s.repeatBrew,
              },
              keys: {
                for (final option in _Mode.values)
                  option: ValueKey('parameters-${option.name}'),
              },
              selected: mode,
              onChanged: (value) {
                if (mode == value) return;
                setState(() {
                  mode = value;
                  _watchSettings();
                });
              },
            ),
          ),
          Expanded(
            child: StreamBuilder<Set<BrewParameter>>(
              key: ValueKey(mode),
              stream: fields,
              builder: (context, snapshot) {
                if (snapshot.hasError) return Center(child: Text(s.dataError));
                final current = snapshot.data;
                if (current == null) {
                  return const Center(child: CircularProgressIndicator());
                }
                return CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                      sliver: SliverList.list(
                        children: _intro(context, current),
                      ),
                    ),
                    for (final group in BrewParameterGroup.values)
                      _group(context, group, current),
                    const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _intro(BuildContext context, Set<BrewParameter> current) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    return switch (mode) {
      _Mode.share => [Text(s.shareFieldsHint)],
      _Mode.repeat => [
        Text(s.repeatFieldsHint),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            key: const ValueKey('parameters-repeat-reset'),
            icon: const Icon(Icons.restore_rounded),
            label: Text(s.restoreRepeatDefaults),
            onPressed: setEquals(current, defaultRepeatParameters)
                ? null
                : () => widget.settings.saveRepeated(defaultRepeatParameters),
          ),
        ),
      ],
      _Mode.show => [
        Text(s.showFieldsHint),
        const SizedBox(height: 4),
        Text(
          s.brewParametersHiddenNote,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              key: const ValueKey('parameters-preset-all'),
              label: Text(s.parametersPresetAll),
              selected: current.isEmpty,
              onSelected: (_) => widget.settings.saveHidden({}),
            ),
            ChoiceChip(
              key: const ValueKey('parameters-preset-essential'),
              label: Text(s.parametersPresetEssential),
              selected: setEquals(current, essentialHiddenParameters),
              onSelected: (_) =>
                  widget.settings.saveHidden(essentialHiddenParameters),
            ),
          ],
        ),
      ],
    };
  }

  Widget _group(
    BuildContext context,
    BrewParameterGroup group,
    Set<BrewParameter> current,
  ) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final rows = [
      for (final field in BrewParameter.values)
        if (field.group == group && mode.includes(field))
          _row(s, field, current),
    ];
    if (rows.isEmpty) return const SliverToBoxAdapter();
    return SliverMainAxisGroup(
      slivers: [
        PinnedHeaderSliver(
          child: ColoredBox(
            color: theme.colorScheme.surface,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 16, 8),
              child: Semantics(
                header: true,
                child: Text(group.label(s), style: theme.textTheme.titleSmall),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverToBoxAdapter(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: Column(children: rows),
            ),
          ),
        ),
      ],
    );
  }

  Widget _row(
    AppLocalizations s,
    BrewParameter field,
    Set<BrewParameter> current,
  ) {
    final included = current.contains(field);
    final lastShared = mode == _Mode.share && included && current.length == 1;
    final needsMethod =
        mode == _Mode.repeat &&
        field.requiresRepeatMethod &&
        !current.contains(BrewParameter.method);
    final locked = lastShared || needsMethod;
    final checked = mode == _Mode.show ? !included : included && !needsMethod;
    final label = switch ((mode, field)) {
      (_Mode.repeat, BrewParameter.coffee) => s.repeatCoffeeLot,
      (_Mode.repeat, BrewParameter.ratio) => s.repeatEspressoTarget,
      _ => field.label(s),
    };
    void toggle() {
      final next = {...current};
      included ? next.remove(field) : next.add(field);
      switch (mode) {
        case _Mode.show:
          widget.settings.saveHidden(next);
        case _Mode.share:
          widget.settings.saveShared(next);
        case _Mode.repeat:
          widget.settings.saveRepeated(next);
      }
    }

    return MergeSemantics(
      child: ListTile(
        enabled: !locked,
        title: Text(label),
        subtitle: switch (field) {
          _ when lastShared => Text(
            s.parameterKeepOneShared,
            key: const ValueKey('parameter-last-shared-hint'),
          ),
          _ when needsMethod => Text(s.repeatNeedsMethod),
          BrewParameter.pourDetails when mode == _Mode.repeat => Text(
            s.repeatPourDetailsHint,
          ),
          _ => null,
        },
        onTap: locked ? null : toggle,
        trailing: Checkbox(
          key: ValueKey('parameter-${mode.name}-${field.name}'),
          value: checked,
          onChanged: locked ? null : (_) => toggle(),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:holybeans/data/preferences/brew_parameter_settings.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/brew_parameter_labels.dart';
import 'package:holybeans/ui/core/journal_sheet.dart';

/// Separate visibility and sharing so presets never appear to affect sharing.
class BrewParametersPage extends StatefulWidget {
  const BrewParametersPage({super.key, required this.settings});

  final BrewParameterSettings settings;

  @override
  State<BrewParametersPage> createState() => _BrewParametersPageState();
}

class _BrewParametersPageState extends State<BrewParametersPage> {
  bool sharing = false;
  late Stream<Set<BrewParameter>> _hidden;
  late Stream<Set<BrewParameter>> _shared;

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
    _hidden = widget.settings.watchHidden();
    _shared = widget.settings.watchShared();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Scaffold(
      appBar: AppBar(title: Text(s.brewParameters)),
      body: StreamBuilder<Set<BrewParameter>>(
        stream: _hidden,
        builder: (context, hiddenSnapshot) => StreamBuilder<Set<BrewParameter>>(
          stream: _shared,
          builder: (context, sharedSnapshot) {
            final hidden = hiddenSnapshot.data;
            final shared = sharedSnapshot.data;
            if (hidden == null || shared == null) {
              return const Center(child: CircularProgressIndicator());
            }
            Set<BrewParameter> hideable(Set<BrewParameter> chosen) => {
              for (final parameter in chosen)
                if (parameter.canHide && parameter.isBrewField) parameter,
            };
            final current = hideable(hidden);
            bool same(Set<BrewParameter> preset) =>
                current.length == preset.length && current.containsAll(preset);
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
                  child: JournalSegments(
                    labels: (s.parameterShow, s.parameterShare),
                    keys: (
                      const ValueKey('parameters-show'),
                      const ValueKey('parameters-share'),
                    ),
                    second: sharing,
                    onChanged: (value) => setState(() => sharing = value),
                  ),
                ),
                Expanded(
                  child: CustomScrollView(
                    key: ValueKey(sharing),
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        sliver: SliverList.list(
                          children: [
                            if (sharing)
                              Text(s.shareFieldsHint)
                            else ...[
                              Text(s.showFieldsHint),
                              const SizedBox(height: 4),
                              Text(s.brewParametersHiddenNote, style: muted),
                              const SizedBox(height: 12),
                              // Two common choices in one tap; the boxes below stay
                              // for anything in between.
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  ChoiceChip(
                                    key: const ValueKey(
                                      'parameters-preset-all',
                                    ),
                                    label: Text(s.parametersPresetAll),
                                    selected: current.isEmpty,
                                    onSelected: (_) =>
                                        widget.settings.saveHidden({}),
                                  ),
                                  ChoiceChip(
                                    key: const ValueKey(
                                      'parameters-preset-essential',
                                    ),
                                    label: Text(s.parametersPresetEssential),
                                    selected: same(essentialHiddenParameters),
                                    onSelected: (_) =>
                                        widget.settings.saveHidden({
                                          ...essentialHiddenParameters,
                                        }),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                      for (final group in BrewParameterGroup.values)
                        if (sharing || group != BrewParameterGroup.coffee)
                          SliverMainAxisGroup(
                            slivers: [
                              PinnedHeaderSliver(
                                child: ColoredBox(
                                  color: theme.colorScheme.surface,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      20,
                                      16,
                                      16,
                                      8,
                                    ),
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        group.label(s),
                                        style: theme.textTheme.titleSmall,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              SliverPadding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                ),
                                sliver: SliverToBoxAdapter(
                                  child: Card(
                                    clipBehavior: Clip.antiAlias,
                                    child: Column(
                                      children: [
                                        for (final parameter
                                            in BrewParameter.values)
                                          if (parameter.group == group &&
                                              (sharing
                                                  ? parameter.canShare
                                                  : parameter.canHide))
                                            _ParameterRow(
                                              parameter: parameter,
                                              sharing: sharing,
                                              checked: sharing
                                                  ? shared.contains(parameter)
                                                  : !hidden.contains(parameter),
                                              locked:
                                                  sharing &&
                                                  shared.length == 1 &&
                                                  shared.contains(parameter),
                                              onChanged: (value) {
                                                if (sharing) {
                                                  widget.settings.saveShared(
                                                    value
                                                        ? {...shared, parameter}
                                                        : ({
                                                            ...shared,
                                                          }..remove(parameter)),
                                                  );
                                                } else {
                                                  widget.settings.saveHidden(
                                                    value
                                                        ? ({...hidden}
                                                            ..remove(parameter))
                                                        : {
                                                            ...hidden,
                                                            parameter,
                                                          },
                                                  );
                                                }
                                              },
                                            ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                      const SliverPadding(padding: EdgeInsets.only(bottom: 32)),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _ParameterRow extends StatelessWidget {
  const _ParameterRow({
    required this.parameter,
    required this.sharing,
    required this.checked,
    required this.locked,
    required this.onChanged,
  });
  final BrewParameter parameter;
  final bool sharing;
  final bool checked;
  final bool locked;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return MergeSemantics(
      child: ListTile(
        title: Text(parameter.label(s)),
        subtitle: locked
            ? Text(
                s.parameterKeepOneShared,
                key: const ValueKey('parameter-last-shared-hint'),
              )
            : null,
        onTap: locked ? null : () => onChanged(!checked),
        trailing: Checkbox(
          key: ValueKey(
            'parameter-${sharing ? 'share' : 'show'}-${parameter.name}',
          ),
          value: checked,
          onChanged: locked ? null : (v) => onChanged(v ?? false),
        ),
      ),
    );
  }
}

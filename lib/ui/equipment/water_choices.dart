import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/domain/water_presets.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/equipment/water_calculator_model.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';

typedef WaterModeInfo = ({String name, String description, IconData icon});

WaterModeInfo modeInfo(AppLocalizations s, WaterCalculationMode mode) =>
    switch (mode) {
      WaterCalculationMode.preset => (
        name: s.waterPresetMode,
        description: s.waterPresetHelp,
        icon: Icons.menu_book_outlined,
      ),
      WaterCalculationMode.custom => (
        name: s.waterCustomMode,
        description: s.waterCustomHelp,
        icon: Icons.adjust,
      ),
      WaterCalculationMode.quantities => (
        name: s.waterQuantitiesMode,
        description: s.waterQuantitiesHelp,
        icon: Icons.scale_outlined,
      ),
    };

Future<WaterCalculationMode?> chooseWaterTask(BuildContext context) {
  final s = AppLocalizations.of(context);
  return showModalBottomSheet<WaterCalculationMode>(
    context: context,
    showDragHandle: true,
    useSafeArea: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            child: Text(
              s.waterModeSection,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final mode in [
            WaterCalculationMode.preset,
            WaterCalculationMode.custom,
            WaterCalculationMode.quantities,
          ])
            Card(
              child: ListTile(
                key: ValueKey('water-task-${mode.name}'),
                leading: Icon(modeInfo(s, mode).icon),
                title: Text(modeInfo(s, mode).name),
                subtitle: Text(modeInfo(s, mode).description),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(context, mode),
              ),
            ),
        ],
      ),
    ),
  );
}

class WaterTargetPicker extends StatelessWidget {
  const WaterTargetPicker({
    super.key,
    required this.model,
    required this.profiles,
  });
  final WaterCalculatorModel model;
  final List<WaterProfile> profiles;

  Future<void> _pick(BuildContext context) async {
    final s = AppLocalizations.of(context);
    final selection = await pickWater(context, profiles);
    if (!context.mounted) return;
    if (selection is WaterProfile) {
      model.useTarget(selection);
    } else if (selection is WaterPreset) {
      final missing = model.missingFor(selection);
      final include = missing.isEmpty
          ? true
          : await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                scrollable: true,
                title: Text(presetLabel(s, selection)),
                content: Text(
                  [
                    s.waterRequiredSalts,
                    for (final salt in missing) '• ${saltLabel(s, salt)}',
                  ].join('\n'),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(s.waterAdapt),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(s.waterUseRecipeSalts),
                  ),
                ],
              ),
            );
      if (context.mounted && include != null) {
        model.choosePreset(selection, includeSalts: include);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Card(
      margin: EdgeInsets.zero,
      color: Theme.of(context).colorScheme.secondaryContainer,
      child: ListTile(
        key: const ValueKey('water-preset'),
        title: Text(
          model.isSavedTarget
              ? model.savedTargetName ?? s.waterSavedTarget
              : presetLabel(s, model.preset),
        ),
        subtitle: Text(
          waterSummary(model.savedTarget ?? model.preset.composition),
        ),
        trailing: const Icon(Icons.search),
        onTap: () => _pick(context),
      ),
    );
  }
}

Future<Object?> pickWater(BuildContext context, List<WaterProfile> profiles) =>
    showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => _TargetList(profiles: profiles),
    );

class _TargetList extends StatefulWidget {
  const _TargetList({required this.profiles});
  final List<WaterProfile> profiles;
  @override
  State<_TargetList> createState() => _TargetListState();
}

class _TargetListState extends State<_TargetList> {
  late bool saved = widget.profiles.isNotEmpty;
  String query = '';

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final media = MediaQuery.of(context);
    final options = [
      if (saved)
        for (final p in widget.profiles)
          (item: p as Object, name: p.name, water: compositionOf(p))
      else
        for (final ref in WaterPreset.values)
          (
            item: ref as Object,
            name: presetLabel(s, ref),
            water: ref.composition,
          ),
    ].where((o) => o.name.toLowerCase().contains(query)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SizedBox(
        height: media.size.height * .78,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      key: const ValueKey('water-search'),
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search),
                        hintText: s.waterSearch,
                      ),
                      onChanged: (value) =>
                          setState(() => query = value.trim().toLowerCase()),
                    ),
                    Wrap(
                      spacing: 8,
                      children: [
                        if (widget.profiles.isNotEmpty)
                          ChoiceChip(
                            label: Text(s.waterMyTargets),
                            selected: saved,
                            onSelected: (_) => setState(() => saved = true),
                          ),
                        ChoiceChip(
                          label: Text(s.waterReferenceTargets),
                          selected: !saved,
                          onSelected: (_) => setState(() => saved = false),
                        ),
                      ],
                    ),
                    if (options.isEmpty) Text(s.waterNoMatches),
                  ],
                ),
              ),
            ),
            SliverList.builder(
              itemCount: options.length,
              itemBuilder: (context, index) {
                final entry = options[index];
                return ListTile(
                  title: Text(entry.name),
                  subtitle: Text(waterSummary(entry.water)),
                  trailing: entry.water.conflictingGh
                      ? Tooltip(
                          message: s.waterConflict,
                          child: Icon(
                            Icons.warning_amber,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        )
                      : null,
                  onTap: () => Navigator.pop(context, entry.item),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

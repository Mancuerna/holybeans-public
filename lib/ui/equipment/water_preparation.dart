import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/water_chemistry.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/form_widgets.dart';
import 'package:holybeans/ui/equipment/water_calculator_fields.dart';
import 'package:holybeans/ui/equipment/water_doses.dart';
import 'package:holybeans/ui/equipment/water_profile_values.dart';

/// Prepare the saved doses proportionally, without running the solver again.
Future<void> prepareWater(BuildContext context, WaterProfile profile) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _Preparation(profile: profile),
    );

class _Preparation extends StatefulWidget {
  const _Preparation({required this.profile});
  final WaterProfile profile;
  @override
  State<_Preparation> createState() => _PreparationState();
}

class _PreparationState extends State<_Preparation> {
  late final recipe = WaterRecipe.fromJson(widget.profile.recipeJson!);
  late final volume = TextEditingController(text: fieldExact(recipe.litres));
  @override
  void initState() {
    super.initState();
    volume.addListener(_volumeChanged);
  }

  void _volumeChanged() => setState(() {});

  @override
  void dispose() {
    volume.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final litres = parseNumber(volume.text);
    final base =
        recipe.baseProfileName ??
        (recipe.baseSource == WaterBaseSource.distilled
            ? s.waterDistilled
            : waterSummary(recipe.base));
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: EdgeInsets.fromLTRB(
          20,
          0,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        children: [
          Text(
            widget.profile.name,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text('${s.waterRecipeBase} · $base'),
          const SizedBox(height: 18),
          waterInput(
            volume,
            s.waterFinalLitres,
            s,
            key: 'water-prepare-litres',
            positive: true,
            maximum: 10000,
          ),
          Wrap(
            spacing: 8,
            children: [
              for (final n in [.5, 1.0, 2.0, 5.0])
                ChoiceChip(
                  label: Text('${fieldNumber(n)} L'),
                  selected: litres == n,
                  onSelected: (_) => volume.text = fieldNumber(n),
                ),
            ],
          ),
          if (litres != null &&
              litres.isFinite &&
              litres > 0 &&
              litres <= 10000)
            WaterDoses(recipe: recipe, litres: litres, checklist: true),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => Navigator.pop(context),
            child: Text(MaterialLocalizations.of(context).closeButtonLabel),
          ),
        ],
      ),
    );
  }
}

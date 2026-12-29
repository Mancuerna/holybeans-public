import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/core/error_report.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/data/repositories/brew_stats.dart';
import 'package:holybeans/data/repositories/extraction_profile_repository.dart';
import 'package:holybeans/data/repositories/history_tools.dart';
import 'package:holybeans/data/repositories/journal_inputs.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/brew_pours.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/domain/shot_curve.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bag_label.dart';
import 'package:holybeans/ui/brews/brew_detail_fields.dart';
import 'package:holybeans/ui/brews/brew_dose_breakdown.dart';
import 'package:holybeans/ui/brews/brew_pours_fields.dart';
import 'package:holybeans/ui/brews/brew_pours_from_curve.dart';
import 'package:holybeans/ui/brews/brew_profile_section.dart';
import 'package:holybeans/ui/brews/espresso_map_page.dart';
import 'package:holybeans/ui/brews/sensory_map_page.dart';
import 'package:holybeans/ui/brews/stock_review_card.dart';
import 'package:holybeans/ui/brews/tasting_widgets.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';
import 'package:holybeans/ui/core/favorite_icon.dart';
import 'package:holybeans/ui/core/formatters.dart';
import 'package:holybeans/ui/core/photo_widgets.dart';
import 'package:holybeans/ui/core/regional_dates.dart';
import 'package:holybeans/ui/profiles/profile_editor_page.dart';
import 'package:holybeans/ui/shell/journal_actions.dart';
import 'package:holybeans/ui/sync/journal_write_feedback.dart';
import 'package:uuid/uuid.dart';

/// Opens the bottom sheet with everything recorded for [brew].
void showBrewDetailsSheet(
  BuildContext context,
  JournalActions actions,
  Brew brew,
  Coffee? coffee,
  JournalData data,
) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  useSafeArea: true,
  builder: (_) => BrewDetailsSheet(
    actions: actions,
    brew: brew,
    coffee: coffee,
    data: data,
  ),
);

/// Everything recorded for [brew]: recipe and results, cost, tasting,
/// equipment and notes, with rate, edit, share and repeat. Parameters
/// hidden in Settings stay out until the user reveals them.
class BrewDetailsSheet extends StatefulWidget {
  const BrewDetailsSheet({
    super.key,
    required this.actions,
    required this.brew,
    required this.coffee,
    required this.data,
  });

  final JournalActions actions;
  final Brew brew;
  final Coffee? coffee;
  final JournalData data;

  @override
  State<BrewDetailsSheet> createState() => _BrewDetailsSheetState();
}

class _BrewDetailsSheetState extends State<BrewDetailsSheet> {
  bool loading = false;
  Object? loadError;
  Object? poursError;
  String? presetName;
  List<String> toolNames = const [];

  @override
  void initState() {
    super.initState();
    final data = widget.data;
    if (data.reads != null) {
      _load();
    } else {
      toolNames = HistoryTools(data.tools).selectedNames(
        data.toolSelections.where((row) => row.brewId == brew.id),
      );
    }
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      loadError = null;
    });
    try {
      final full = await widget.actions.read.queries.brew(widget.brew.id);
      if (full == null) throw StateError('Brew no longer exists');
      final names = await widget.data.reads!.brewToolNames(full.id);
      final preset = full.equipmentPresetId == null
          ? null
          : await widget.actions.read.queries.presetName(
              full.equipmentPresetId!,
            );
      if (mounted) {
        setState(() {
          brew = full;
          presetName = preset;
          toolNames = names;
          loading = false;
        });
      }
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        setState(() {
          loadError = error;
          loading = false;
        });
      }
    }
  }

  bool reveal = false;
  late bool favorite = widget.brew.isFavorite;

  Future<void> _toggleFavorite() async {
    final next = !favorite;
    // A message would hide behind the sheet; the heart and the note below
    // the header say it here.
    final saved = await actions.commands.setBrewFavorite(
      brew,
      favorite: next,
      announce: false,
    );
    if (saved && mounted) {
      setState(() => favorite = next);
    }
  }

  // Asked once, so revealing hidden values does not reload them.
  late final Stream<List<String>> photos = widget.actions.read.queries
      .watchBrewPhotos(widget.brew.id);
  late final Future<({ShotCurve curve, String source})?> curve = widget
      .actions
      .read
      .queries
      .brewCurve(widget.brew.id);

  /// The brew shown; blooms and pours saved from its curve update it here.
  late Brew brew = widget.brew;
  JournalActions get actions => widget.actions;

  Future<void> _saveProfile(ShotCurve recording) async {
    final s = AppLocalizations.of(context);
    try {
      final name = brew.profileName?.trim().isNotEmpty == true
          ? brew.profileName!
          : widget.coffee?.name ?? brew.methodName;
      final profile = ExtractionProfile.fromShot(
        id: const Uuid().v4(),
        name: name.substring(0, name.length.clamp(0, 80)),
        curve: recording,
        doseGrams: brew.doseGrams,
        temperatureC: brew.temperatureC,
        targetGrams: brew.beverageGrams,
      );
      await Navigator.of(context).push<ExtractionProfile>(
        MaterialPageRoute(
          builder: (_) => ProfileEditorPage(
            profile: profile,
            onSave: ExtractionProfileRepository(
              actions.commands.backupCenter.database,
            ).save,
          ),
        ),
      );
    } catch (error, stack) {
      reportError(error, stack);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(s.profileError)));
      }
    }
  }

  /// Closes the sheet, then runs [action] from the screen below.
  void _closeThen(VoidCallback action) {
    Navigator.pop(context);
    action();
  }

  /// The map for the brew's EY and TDS: the sensory map (a study of drip
  /// coffee) for filter, the espresso map, with its ratio, for espresso.
  Widget? _extractionMap(BuildContext context, BrewDetailFields fields) {
    final s = AppLocalizations.of(context);
    final espresso = fields.espresso;
    final ey = fields.ey;
    final tds = fields.tds;
    if (ey == null || !ey.isFinite || ey <= 0) return null;
    if (tds == null || !tds.isFinite || tds <= 0) return null;
    final ratio = switch ((brew.beverageGrams, brew.doseGrams)) {
      (final beverage?, final dose?) when dose > 0 => beverage / dose,
      _ => null,
    };
    if (espresso && ratio == null) return null;
    void open(Widget page) =>
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => page));
    return espresso
        ? TextButton.icon(
            key: const ValueKey('open-espresso-map-button'),
            onPressed: () => open(
              EspressoMapPage(eyPercent: ey, tdsPercent: tds, ratio: ratio!),
            ),
            icon: const Icon(Icons.grid_view_rounded),
            label: Text(s.openEspressoMap),
          )
        : TextButton.icon(
            key: const ValueKey('open-sensory-map-button'),
            onPressed: () =>
                open(SensoryMapPage(eyPercent: ey, tdsPercent: tds)),
            icon: const Icon(Icons.scatter_plot_rounded),
            label: Text(s.openSensoryMap),
          );
  }

  /// Favourite, rate, edit and share.
  List<Widget> _headerActions(AppLocalizations s, Coffee? coffee) => [
    if (brew.methodId != null)
      IconButton(
        key: const ValueKey('brew-detail-favorite'),
        tooltip: favorite ? s.unmarkFavoriteRecipe : s.markFavoriteRecipe,
        isSelected: favorite,
        icon: FavoriteIcon(selected: favorite),
        onPressed: _toggleFavorite,
      ),
    IconButton(
      key: const ValueKey('brew-detail-rate'),
      tooltip: s.rateBrew,
      icon: const Icon(Icons.rate_review_outlined),
      onPressed: () =>
          _closeThen(() => actions.commands.rateBrew(brew, coffee)),
    ),
    IconButton(
      key: const ValueKey('brew-detail-edit'),
      tooltip: s.editBrew,
      icon: const Icon(Icons.edit_outlined),
      onPressed: () => _closeThen(
        () => actions.navigation.openBrewForm(
          widget.data.coffees,
          existing: brew,
        ),
      ),
    ),
    IconButton(
      key: const ValueKey('brew-detail-share'),
      tooltip: s.shareText,
      icon: const Icon(Icons.ios_share_rounded),
      onPressed: coffee == null
          ? null
          : () => _closeThen(
              () => actions.commands.shareBrew(
                brew,
                coffee,
                widget.data.componentsOf(coffee.id),
              ),
            ),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    if (loading || loadError != null) {
      return SizedBox(
        height: 200,
        child: Center(
          child: loading
              ? const CircularProgressIndicator()
              : TextButton(
                  onPressed: _load,
                  child: Text(AppLocalizations.of(context).dataError),
                ),
        ),
      );
    }

    final s = AppLocalizations.of(context);
    final coffee = widget.coffee;
    final method = actions.read.methods
        .where((row) => row.id == brew.methodId)
        .firstOrNull;
    final pours = BrewPours.fromStorage(
      bloomCount: brew.bloomCount,
      pourCount: brew.pourCount,
      phasesJson: brew.pourPhasesJson,
    );
    final fields = BrewDetailFields(
      strings: s,
      brew: brew,
      method: method,
      pours: pours,
      tools: toolNames,
      hidden: actions.read.hiddenParameters,
      reveal: reveal,
      cost: coffee == null
          ? null
          : brewCost(
              brew,
              pricePerKgByCoffee([coffee], actions.read.latestLots),
            ),
    );
    final rating = fields.rating;
    final map = _extractionMap(context, fields);
    final locale = regionalLocale.toString();
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: DetailSheetContent(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DetailHeader(
                  title: coffee?.name ?? '—',
                  onTitleTap: coffee == null
                      ? null
                      : () => actions.navigation.showCoffeeDetails(
                          coffee,
                          widget.data,
                        ),
                  subtitle: [
                    brew.methodName,
                    if (actions.read.latestLots
                            .where((l) => l.coffeeId == brew.coffeeId)
                            .length >
                        1)
                      if (actions.read.latestLots
                              .where((l) => l.id == brew.lotId)
                              .firstOrNull
                          case final lot?)
                        bagLabel(lot, s),

                    ?presetName,
                    formatBrewTimestamp(brew, regionalLocale),
                    if (brew.archivedAtMs != null) s.archivedStatus,
                  ].join(', '),
                  leading: rating == null
                      ? null
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: RatingBadge(
                            rating: rating,
                            localeName: locale,
                            semanticLabel:
                                '${s.rating}: ${formatDecimal(rating, pattern: '0.#', locale: locale)} / 10',
                          ),
                        ),
                  actions: _headerActions(s, coffee),
                ),
                if (brew.stockReviewPending == true)
                  StockReviewCard(
                    repository: actions.commands.mutations,
                    brew: brew,
                    onResolved: (updated) {
                      if (mounted) setState(() => brew = updated);
                    },
                  ),
                if (favorite) _FavoriteNote(methodName: brew.methodName),
                if (fields.stats.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  StatGrid(
                    minimumTileWidth: 140,
                    compact: true,
                    items: fields.stats,
                  ),
                ],
                if (brew.frozenPortionId != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: BrewDoseBreakdown(
                      brew: brew,
                      portions: actions.read.portions,
                    ),
                  ),
                if (fields.hiddenCount > 0)
                  _RevealHiddenButton(
                    count: fields.hiddenCount,
                    revealed: reveal,
                    onPressed: () => setState(() => reveal = !reveal),
                  ),
                if (map != null || fields.formattedCost != null)
                  _MapAndCost(map: map, cost: fields.formattedCost),
                if (fields.equipment.isNotEmpty)
                  ExpansionTile(
                    key: const ValueKey('brew-detail-equipment'),
                    initiallyExpanded: true,
                    tilePadding: EdgeInsets.zero,
                    title: _SectionTitle(s.equipment),
                    children: fields.equipment,
                  ),
                if (brew.extractionProfileJson case final source?)
                  BrewProfileSnapshot(source: source),
                BrewCurveSection(
                  onSaveProfile: fields.espresso ? _saveProfile : null,
                  espresso: fields.espresso,
                  curve: curve,
                  firstDripMs: brew.firstDripSeconds == null
                      ? null
                      : brew.firstDripSeconds! * 1000,
                ),
                if (fields.showPhases)
                  BrewPourDetails(pours: pours, doseGrams: brew.doseGrams),
                if (!pours.hasAllPhases && !fields.espresso)
                  BrewPoursFromCurve(
                    curve: curve,
                    brew: brew,
                    error: poursError == null
                        ? null
                        : journalWriteErrorText(
                            context,
                            poursError,
                            s.saveFailed,
                          ),
                    onSave: (found) async {
                      try {
                        await actions.commands.mutations.setBrewPours(
                          brew.id,
                          found,
                        );
                        final saved = await actions.read.queries.brew(brew.id);
                        if (saved == null || !mounted) return;
                        setState(() {
                          brew = saved;
                          poursError = null;
                        });
                      } catch (error, stack) {
                        reportError(error, stack);
                        if (mounted) setState(() => poursError = error);
                      }
                    },
                  ),
                _TastingSection(brew: brew),
                if (fields.notes case final notes?) ...[
                  const SizedBox(height: 12),
                  DetailRow(s.notes, notes, stacked: true),
                ],
                if (actions.read.photos case final store?
                    when reveal ||
                        !actions.read.hiddenParameters.contains(
                          BrewParameter.photos,
                        ))
                  StreamBuilder<List<String>>(
                    stream: photos,
                    builder: (context, snapshot) =>
                        switch (snapshot.data ?? const []) {
                          [] => const SizedBox.shrink(),
                          final files => Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: DetailPhotos(
                              store: store,
                              files: files,
                              label: s.brewPhoto,
                            ),
                          ),
                        },
                  ),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
            child: Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: const ValueKey('brew-detail-repeat'),
                    onPressed: () => _closeThen(
                      () => actions.navigation.openBrewForm(
                        widget.data.coffees,
                        seed: brew,
                        repeat: true,
                      ),
                    ),
                    icon: const Icon(Icons.replay_rounded),
                    label: Text(s.repeatBrew, textAlign: TextAlign.center),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    key: const ValueKey('brew-detail-compare'),
                    onPressed: () => _closeThen(
                      () => actions.navigation.compareBrew(brew, widget.data),
                    ),
                    icon: const Icon(Icons.compare_arrows_rounded),
                    label: Text(
                      s.compareBrewAction,
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// Says this brew is the favourite recipe of its coffee and method.
class _FavoriteNote extends StatelessWidget {
  const _FavoriteNote({required this.methodName});

  final String methodName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        key: const ValueKey('brew-detail-favorite-note'),
        children: [
          Icon(
            Icons.favorite_rounded,
            size: 18,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              AppLocalizations.of(context).favoriteRecipeNote(methodName),
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows or hides the values of parameters hidden in Settings.
class _RevealHiddenButton extends StatelessWidget {
  const _RevealHiddenButton({
    required this.count,
    required this.revealed,
    required this.onPressed,
  });

  final int count;
  final bool revealed;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: TextButton.icon(
        key: const ValueKey('brew-detail-hidden'),
        onPressed: onPressed,
        icon: Icon(
          revealed ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
        label: Text(
          '${s.hiddenDataCount(count)}, '
          '${revealed ? s.hideHiddenData : s.showHiddenData}',
        ),
      ),
    );
  }
}

/// Keep the map and cost together when both fit, including with larger text.
class _MapAndCost extends StatelessWidget {
  const _MapAndCost({required this.map, required this.cost});

  final Widget? map;
  final String? cost;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(color: theme.colorScheme.outlineVariant),
        ),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          ?map,
          if (cost case final amount?)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    AppLocalizations.of(context).brewCost,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    amount,
                    style: AppTheme.figures(theme.textTheme.titleLarge),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// The taste compass and flavour radar, when the brew was tasted.
class _TastingSection extends StatelessWidget {
  const _TastingSection({required this.brew});

  final Brew brew;

  @override
  Widget build(BuildContext context) {
    final tasting = BrewTasting.of(brew);
    if (tasting.isEmpty) return const SizedBox.shrink();
    final s = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 16, bottom: 8),
          child: _SectionTitle(s.tasting),
        ),
        if ((brew.tasteBalance, brew.tasteStrength) case (
          final balance?,
          final strength?,
        )) ...[
          Text(
            compassLabel(s, balance, strength),
            key: const ValueKey('brew-detail-compass'),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          Text(compassAdvice(s, balance, strength)!),
        ],
        if (tasting.scores.any((score) => score != null)) ...[
          const SizedBox(height: 8),
          Center(child: FlavorRadar(scores: tasting.scores)),
        ],
      ],
    );
  }
}

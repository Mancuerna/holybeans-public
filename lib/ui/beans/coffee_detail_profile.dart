import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/altitude.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/detail_widgets.dart';

/// Each origin keeps its location and facts together, even in a blend.
class CoffeeDetailProfile extends StatelessWidget {
  const CoffeeDetailProfile({
    super.key,
    required this.components,
    required this.flavorProfile,
  });

  final List<CoffeeComponent> components;
  final String? flavorProfile;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final multiple = components.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, origin) in components.indexed) ...[
          if (multiple)
            Padding(
              padding: const EdgeInsets.only(top: 12, bottom: 4),
              child: Text(
                s.originNumber(index + 1),
                style: theme.textTheme.titleSmall,
              ),
            ),
          _OriginProfile(origin: origin),
          if (multiple) ...extraOriginRows(s, origin),
        ],
        if (flavorProfile?.trim() case final profile? when profile.isNotEmpty)
          _TastingNotes(profile: profile),
      ],
    );
  }
}

/// Extra facts about a single origin appear alongside purchase information.
List<Widget> extraOriginRows(AppLocalizations s, CoffeeComponent origin) => [
  if (origin.farm?.trim() case final farm? when farm.isNotEmpty)
    DetailRow.compact(s.farm, farm),
  if (origin.harvest?.trim() case final harvest? when harvest.isNotEmpty)
    DetailRow.compact(s.harvest, harvest),
];

class _OriginProfile extends StatelessWidget {
  const _OriginProfile({required this.origin});
  final CoffeeComponent origin;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final location = [origin.region, origin.country]
        .whereType<String>()
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .join(', ');
    final altitude = altitudeLabel(
      origin.altitudeMeters,
      origin.altitudeMaxMeters,
    );
    final facts = [
      (Icons.eco_outlined, s.variety, origin.variety?.trim()),
      (Icons.bubble_chart_outlined, s.process, origin.process?.trim()),
      (Icons.person_outline, s.producer, origin.producer?.trim()),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (location.isNotEmpty || altitude != null)
          Text(
            [if (location.isNotEmpty) location, ?altitude].join(' · '),
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        for (final (icon, label, value) in facts)
          if (value != null && value.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: _OriginFact(icon: icon, label: label, value: value),
            ),
      ],
    );
  }
}

class _OriginFact extends StatelessWidget {
  const _OriginFact({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final heading = Row(
      children: [
        Icon(icon, size: 18, color: muted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(color: muted),
          ),
        ),
      ],
    );
    final text = Text(
      value,
      style: theme.textTheme.bodyLarge?.copyWith(
        fontWeight: FontWeight.w600,
        height: 1.3,
      ),
    );
    final width = MediaQuery.textScalerOf(context).scale(108);
    return MergeSemantics(
      child: LayoutBuilder(
        builder: (_, box) => box.maxWidth < width * 2.4
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [heading, text],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: width, child: heading),
                  Expanded(child: text),
                ],
              ),
      ),
    );
  }
}

class _TastingNotes extends StatefulWidget {
  const _TastingNotes({required this.profile});
  final String profile;
  @override
  State<_TastingNotes> createState() => _TastingNotesState();
}

class _TastingNotesState extends State<_TastingNotes> {
  bool expanded = false;

  @override
  Widget build(BuildContext context) => Semantics(
    label: AppLocalizations.of(context).flavorProfile,
    expanded: expanded,
    child: InkWell(
      onTap: () => setState(() => expanded = !expanded),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FlavorNotes(profile: widget.profile, compact: !expanded),
          ),
        ),
      ),
    ),
  );
}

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
    required this.coffee,
  });

  final List<CoffeeComponent> components;
  final Coffee coffee;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final multiple = components.length > 1;
    final decaf = coffee.isDecaf ? 100 : coffee.decafPercent ?? 0;
    final robusta = coffee.robustaPercent ?? 0;
    // Robusta is measured within the regular part, not the entire blend.
    final composition = [
      if (decaf == 100) s.decaf else if (decaf > 0) s.beanDecafShare(decaf),
      if (robusta > 0 && decaf < 100)
        decaf == 0
            ? s.beanRobustaShare(robusta)
            : s.beanRegularRobustaShare(robusta),
    ];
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
        ],
        if (composition.isNotEmpty)
          Padding(
            key: coffee.isDecaf ? const ValueKey('coffee-decaf-chip') : null,
            padding: const EdgeInsets.only(top: 4),
            child: _ProfileFact(
              icon: Icons.pie_chart_outline,
              label: s.beanComposition,
              value: composition.join('\n'),
            ),
          ),
        if (coffee.flavorProfile?.trim() case final profile?
            when profile.isNotEmpty)
          _TastingNotes(profile: profile),
      ],
    );
  }
}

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
      (Icons.cottage_outlined, s.farm, origin.farm?.trim()),
      (Icons.calendar_month_outlined, s.harvest, origin.harvest?.trim()),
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
              child: _ProfileFact(icon: icon, label: label, value: value),
            ),
      ],
    );
  }
}

class _ProfileFact extends StatelessWidget {
  const _ProfileFact({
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
    final width = MediaQuery.textScalerOf(context).scale(116);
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

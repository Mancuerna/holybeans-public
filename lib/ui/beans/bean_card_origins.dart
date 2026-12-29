import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/altitude.dart';
import 'package:holybeans/domain/coffee_countries.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/beans/bean_card_line.dart';

/// Each component of a blend keeps its own flag, process and producer.
class BeanCardOrigins extends StatelessWidget {
  const BeanCardOrigins(this.components, {super.key});

  final List<CoffeeComponent> components;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = AppLocalizations.of(context);
    final secondary = theme.colorScheme.onSurfaceVariant;
    final normal = theme.textTheme.bodyMedium!.copyWith(height: 1.35);
    final strong = normal.copyWith(fontWeight: FontWeight.w600);
    final rows = <Widget>[];

    Widget fact(IconData icon, Widget text) => Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.only(top: 1, end: 6),
          child: Icon(icon, size: 16, color: secondary),
        ),
        Flexible(child: text),
      ],
    );

    for (final component in components) {
      final country = component.country?.trim() ?? '';
      final region = component.region?.trim() ?? '';
      final flag = coffeeCountryFor(component.country)?.flag;
      final variety = component.variety?.trim() ?? '';
      final altitude = altitudeLabel(
        component.altitudeMeters,
        component.altitudeMaxMeters,
      );
      final process = component.process?.trim() ?? '';
      final producer = component.producer?.trim() ?? '';
      final lines = <Widget>[
        if (country.isNotEmpty || region.isNotEmpty)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (flag != null)
                ExcludeSemantics(child: Text('$flag  ', style: normal)),
              Expanded(
                child: BeanCardLine(
                  country.isEmpty ? region : country,
                  style: strong,
                  suffix: country.isNotEmpty && region.isNotEmpty
                      ? TextSpan(
                          text: ' · $region',
                          style: normal.copyWith(color: secondary),
                        )
                      : null,
                ),
              ),
            ],
          ),
        if (variety.isNotEmpty || altitude != null)
          _VarietyAndAltitude(
            variety: variety.isEmpty
                ? null
                : fact(
                    Icons.eco_outlined,
                    BeanCardLine(variety, style: strong, label: s.variety),
                  ),
            altitude: altitude == null
                ? null
                : fact(
                    Icons.landscape_outlined,
                    Text(
                      altitude,
                      style: normal,
                      semanticsLabel: '${s.altitude}: $altitude',
                    ),
                  ),
          ),
        if (process.isNotEmpty)
          fact(
            Icons.bubble_chart_outlined,
            BeanCardLine(
              process,
              style: strong,
              label: s.process,
              process: true,
            ),
          ),
        if (producer.isNotEmpty)
          fact(
            Icons.person_outline,
            BeanCardLine(
              producer,
              style: normal.copyWith(color: secondary),
              label: s.producer,
            ),
          ),
      ];
      if (lines.isEmpty) continue;
      if (rows.isNotEmpty) rows.add(const Divider(height: 14));
      rows.add(
        Column(
          key: ValueKey('bean-origin-${component.id}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: lines,
        ),
      );
    }
    if (rows.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 7),
      child: Column(children: rows),
    );
  }
}

class _VarietyAndAltitude extends StatelessWidget {
  const _VarietyAndAltitude({required this.variety, required this.altitude});

  final Widget? variety;
  final Widget? altitude;

  @override
  Widget build(BuildContext context) {
    if (variety == null) return altitude!;
    if (altitude == null) return variety!;
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < MediaQuery.textScalerOf(context).scale(14) * 15) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 4,
            children: [variety!, altitude!],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: variety!),
            const SizedBox(width: 10),
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
              child: altitude,
            ),
          ],
        );
      },
    );
  }
}

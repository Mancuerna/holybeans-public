import 'package:flutter/material.dart';

/// Keeps the headline visible when a detail section is folded.
class BeanDetailSection extends StatelessWidget {
  const BeanDetailSection({
    super.key,
    required this.title,
    required this.summary,
    this.subtitle,
    required this.children,
    this.initiallyExpanded = true,
  });

  final String title;
  final String summary;
  final Widget? subtitle;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = Border(
      top: BorderSide(color: theme.colorScheme.outlineVariant),
    );
    return ExpansionTile(
      shape: border,
      collapsedShape: border,
      initiallyExpanded: initiallyExpanded,
      dense: true,
      minTileHeight: 48,
      tilePadding: EdgeInsets.zero,
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      subtitle: subtitle,
      title: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        children: [
          Semantics(
            header: true,
            child: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Text(
            summary,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
      children: children,
    );
  }
}

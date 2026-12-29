import 'package:flutter/material.dart';
import 'package:holybeans/core/decimal_format.dart';
import 'package:holybeans/domain/flavor_descriptors.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/flavor_note_chip.dart';
import 'package:holybeans/ui/core/flavor_note_labels.dart';
import 'package:holybeans/ui/core/semantic_colors.dart';

/// One value in a [StatGrid], e.g. "Dose" / "18 g".
class StatItem {
  const StatItem(
    this.label,
    this.value, {
    this.caption,
    this.key,
    this.frozen = false,
    this.onTap,
  });

  final String label;
  final String value;
  final String? caption;
  final Key? key;
  final bool frozen;
  final VoidCallback? onTap;
}

/// Dense grid of labelled values used by detail sheets.
///
/// Uses three columns on phones and falls back to two when the text is
/// enlarged, so values keep a readable width.
class StatGrid extends StatelessWidget {
  const StatGrid({
    super.key,
    required this.items,
    this.minimumTileWidth,
    this.grouped = false,
    this.compact = false,
    this.maxColumns = 3,
  });

  final List<StatItem> items;
  final double? minimumTileWidth;
  final bool grouped;
  final bool compact;
  final int maxColumns;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    const gap = 12.0;
    final largeText = MediaQuery.textScalerOf(context).scale(10) > 15;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = maxColumns.clamp(
          1,
          largeText ||
                  constraints.maxWidth < 300 ||
                  (minimumTileWidth != null &&
                      (constraints.maxWidth - gap * 2) / 3 < minimumTileWidth!)
              ? 2
              : 3,
        );
        if (grouped && items.length <= columns) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (index, item) in items.indexed) ...[
                if (index > 0)
                  Container(
                    width: 1,
                    height: 40,
                    margin: const EdgeInsets.fromLTRB(8, 8, 12, 0),
                    color: Theme.of(context).colorScheme.outlineVariant,
                  ),
                Expanded(
                  key: item.key,
                  child: _StatTile(item: item, ruled: false),
                ),
              ],
            ],
          );
        }
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: compact ? 3 : 4,
          children: [
            for (final item in items)
              SizedBox(
                key: item.key,
                width: width,
                child: _StatTile(item: item, ruled: !grouped, compact: compact),
              ),
          ],
        );
      },
    );
  }
}

/// Text that wraps between words but never splits one: when its longest
/// word is wider than the space (a long word with large system text or a
/// wide system font), the whole text shrinks just enough to fit it.
class WordSafeText extends StatelessWidget {
  const WordSafeText(this.text, {super.key, required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final words = text.split(RegExp(r'\s+'));
      final direction = Directionality.of(context);
      final scaler = MediaQuery.textScalerOf(context);
      double longestAt(TextStyle style) {
        var longest = 0.0;
        for (final word in words) {
          final painter = TextPainter(
            text: TextSpan(text: word, style: style),
            textScaler: scaler,
            textDirection: direction,
            maxLines: 1,
          )..layout();
          if (painter.width > longest) longest = painter.width;
          painter.dispose();
        }
        return longest;
      }

      // Android scales large text non-linearly, so shrink and measure
      // again until the longest word fits.
      final room = constraints.maxWidth;
      var fitted = style;
      var longest = longestAt(fitted);
      for (var tries = 0; longest > room && tries < 4; tries++) {
        fitted = fitted.copyWith(
          fontSize: (fitted.fontSize ?? 14) * room / longest * 0.99,
        );
        longest = longestAt(fitted);
      }
      return Text(text, style: fitted);
    },
  );
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.item,
    required this.ruled,
    this.compact = false,
  });
  final bool compact;
  final bool ruled;

  final StatItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tile = Semantics(
      button: item.onTap != null,
      onTap: item.onTap,
      container: true,
      label: [
        item.label,
        item.value,
        if (item.caption != null) item.caption!,
      ].join(', '),
      excludeSemantics: true,
      // A ruled cell, like a lab sheet's: the figures carry the weight.
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: ruled
              ? Border(top: BorderSide(color: colors.outlineVariant))
              : null,
        ),
        child: Padding(
          padding: compact
              ? const EdgeInsets.fromLTRB(0, 5, 4, 3)
              : const EdgeInsets.fromLTRB(0, 8, 4, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (item.onTap == null)
                WordSafeText(
                  item.label,
                  style: theme.textTheme.labelMedium!.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                )
              else
                Row(
                  children: [
                    Flexible(
                      child: WordSafeText(
                        item.label,
                        style: theme.textTheme.labelMedium!.copyWith(
                          color: colors.primary,
                        ),
                      ),
                    ),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: colors.primary,
                    ),
                  ],
                ),
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(
                  item.value,
                  maxLines: 1,
                  style: AppTheme.figures(
                    theme.textTheme.headlineSmall,
                  ).copyWith(color: item.frozen ? frozenColor(context) : null),
                ),
              ),
              if (item.caption != null)
                Text(
                  item.caption!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    return item.onTap == null
        ? tile
        : InkWell(excludeFromSemantics: true, onTap: item.onTap, child: tile);
  }
}

/// Title block for detail sheets: compact secondary actions, the item
/// name and an optional subtitle. The sheet itself says what it is, so no
/// label sits above the name.
class DetailHeader extends StatelessWidget {
  const DetailHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.actions = const [],
    this.onTitleTap,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final VoidCallback? onTitleTap;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The actions get a row of their own, so the title, often a long
        // coffee name, has the whole width.
        if (actions.isNotEmpty)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null)
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: leading,
                    ),
                  ),
                ...actions,
              ],
            ),
          ),
        Semantics(
          header: true,
          button: onTitleTap != null,
          child: onTitleTap == null
              ? Text(title, style: theme.textTheme.headlineSmall)
              : InkWell(
                  onTap: onTitleTap,
                  borderRadius: BorderRadius.circular(8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            title,
                            style: theme.textTheme.headlineSmall,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Icon(Icons.chevron_right_rounded, size: 24),
                      ],
                    ),
                  ),
                ),
        ),
        if (subtitle != null && subtitle!.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }
}

/// Small star badge for 0–10 ratings on cards.
class RatingBadge extends StatelessWidget {
  const RatingBadge({
    super.key,
    required this.rating,
    required this.localeName,
    required this.semanticLabel,
  });

  final double rating;
  final String localeName;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Semantics(
      label: semanticLabel,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 15, color: colors.onSurfaceVariant),
          const SizedBox(width: 2),
          Text(
            formatDecimal(rating, pattern: '0.#', locale: localeName),
            style: AppTheme.figures(theme.textTheme.titleLarge)
                .copyWith(color: colors.onSurface),
          ),
        ],
      ),
    );
  }
}

/// Grams with at most one decimal, e.g. "18 g" or "17,5 g".
/// Grams with one decimal at most and the language's grouping, so large
/// totals read the same everywhere ("1,466.3 g", "14.839 g").
String formatGrams(double grams, String localeName) =>
    '${formatDecimal(grams, pattern: '#,##0.#', locale: localeName)} g';

/// Tasting notes from a comma-separated flavour profile, as small chips.
class FlavorNotes extends StatelessWidget {
  const FlavorNotes({super.key, required this.profile, this.compact = false});

  final String profile;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final notes = splitFlavorNotes(profile);
    if (notes.isEmpty) return const SizedBox.shrink();
    final labels = [for (final note in notes) flavorNoteLabel(note, s)];
    return Semantics(
      label: labels.join(', '),
      excludeSemantics: true,
      child: compact
          ? LayoutBuilder(
              builder: (context, constraints) =>
                  _compactRow(context, labels, constraints.maxWidth),
            )
          : Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final note in notes) FlavorNoteChip(note: note)],
            ),
    );
  }

  /// Keep one line, reserving room for the count only when notes are hidden.
  Widget _compactRow(BuildContext context, List<String> labels, double width) {
    const gap = 6.0;
    final style = FlavorNoteChip.compactStyle(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    );
    double measure(String label) {
      painter.text = TextSpan(style: style, text: label);
      painter.layout();
      return painter.width.ceilToDouble() + FlavorNoteChip.compactInsets(label);
    }

    var used = 0.0;
    var visible = 1;
    for (var i = 0; i < labels.length; i++) {
      used += (i == 0 ? 0 : gap) + measure(labels[i]);
      if (used > width) break;
      final hidden = labels.length - i - 1;
      if (hidden == 0 || used + gap + measure('+$hidden') <= width) {
        visible = i + 1;
      }
    }
    painter.dispose();
    final hidden = labels.length - visible;
    return Row(
      spacing: gap,
      children: [
        for (final label in labels.take(visible - 1))
          FlavorNoteChip(note: label, compact: true),
        Flexible(
          child: FlavorNoteChip(note: labels[visible - 1], compact: true),
        ),
        if (hidden > 0) FlavorNoteChip(note: '+$hidden', compact: true),
      ],
    );
  }
}

/// "Just now", "12 min ago", "3 h ago", "Yesterday" or "4 days ago".
String relativeTime(AppLocalizations s, DateTime time, DateTime now) {
  final elapsed = now.difference(time);
  if (elapsed.inMinutes < 1) return s.justNow;
  if (elapsed.inHours < 1) return s.minutesAgo(elapsed.inMinutes);
  if (elapsed.inDays < 1) return s.hoursAgo(elapsed.inHours);
  return s.daysAgo(elapsed.inDays);
}

/// [relativeTime] inside a sentence, after a comma: "Meticulous, 2 days
/// ago" rather than "…, Hace 2 días".
String relativeTimeInline(AppLocalizations s, DateTime time, DateTime now) {
  final text = relativeTime(s, time, now);
  return text.isEmpty ? text : text[0].toLowerCase() + text.substring(1);
}

/// A duration in days, or in whole weeks from two weeks on; zero is today.
String dayOrWeekSpan(AppLocalizations s, int days) => days == 0
    ? s.today
    : days >= 14
    ? s.weeksCount(days ~/ 7)
    : s.daysCount(days);

/// Scrollable padded body of a details bottom sheet.
class DetailSheetContent extends StatelessWidget {
  const DetailSheetContent({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SingleChildScrollView(
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
          child: child,
        ),
      ),
    ),
  );
}

/// A labelled value: side by side on wide screens, stacked when narrow,
/// with large text or when [stacked] (e.g. long notes).
class DetailRow extends StatelessWidget {
  const DetailRow(this.label, this.value, {super.key, this.stacked = false})
    : compact = false;
  const DetailRow.compact(this.label, this.value, {super.key})
    : stacked = false,
      compact = true;

  final bool compact;

  final String label;
  final String value;
  final bool stacked;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: compact ? 8 : 10),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final theme = Theme.of(context);
        final labelText = Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        );
        final valueText = Text(
          value,
          style:
              (compact ? theme.textTheme.bodyMedium : theme.textTheme.bodyLarge)
                  ?.copyWith(fontWeight: stacked ? null : FontWeight.w600),
        );
        final largeText = MediaQuery.textScalerOf(context).scale(10) > 15;
        if (stacked || largeText || constraints.maxWidth < 300) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelText, const SizedBox(height: 2), valueText],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: constraints.maxWidth * (compact ? 0.33 : 0.4),
              child: labelText,
            ),
            const SizedBox(width: 12),
            Expanded(child: valueText),
          ],
        );
      },
    ),
  );
}

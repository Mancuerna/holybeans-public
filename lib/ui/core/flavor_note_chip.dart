import 'package:flutter/material.dart';
import 'package:holybeans/domain/flavor_descriptors.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/app_theme.dart';
import 'package:holybeans/ui/core/flavor_note_labels.dart';
import 'package:holybeans/ui/core/flavor_note_symbols.dart';
import 'package:holybeans/ui/core/monochrome_emoji.dart';

/// The same group keeps its hue across saved, editable and suggested notes.
extension FlavorPalette on FlavorGroup {
  Color accent(Brightness brightness) {
    final (light, dark) = switch (this) {
      FlavorGroup.redFruit => (0xFFD4194E, 0xFFFF7299),
      FlavorGroup.darkFruit => (0xFF354DDE, 0xFF9EADFF),
      FlavorGroup.orchard => (0xFF21894A, 0xFF76DA92),
      FlavorGroup.stoneFruit => (0xFFDF6716, 0xFFFFAD76),
      FlavorGroup.driedFruit => (0xFF873885, 0xFFD995D7),
      FlavorGroup.citrus => (0xFFAB9200, 0xFFF0E551),
      FlavorGroup.zesty => (0xFF598100, 0xFFB4DB4C),
      FlavorGroup.tropical => (0xFFE18B0D, 0xFFFFB74C),
      FlavorGroup.blossom => (0xFF9837BF, 0xFFDC97FF),
      FlavorGroup.petals => (0xFFBF3885, 0xFFFF95CE),
      FlavorGroup.sugar => (0xFFCA8900, 0xFFFFCC42),
      FlavorGroup.chocolate => (0xFF86452E, 0xFFEEAC8B),
      FlavorGroup.nuts => (0xFF99600D, 0xFFEAB875),
      FlavorGroup.spices => (0xFFBF4217, 0xFFFF845C),
      FlavorGroup.tea => (0xFF00786C, 0xFF48DCC3),
      FlavorGroup.herbs => (0xFF137747, 0xFF51D68A),
      FlavorGroup.fermentation => (0xFF8C1847, 0xFFED83A3),
      FlavorGroup.roast => (0xFF625450, 0xFFCAB6A9),
    };
    return Color(brightness == Brightness.dark ? dark : light);
  }

  ({Color background, Color ink, Color border}) colors(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    final seed = accent(scheme.brightness);
    return (
      background: Color.alphaBlend(
        seed.withValues(alpha: dark ? .145 : .115),
        scheme.surfaceContainerLowest,
      ),
      ink: Color.lerp(seed, scheme.onSurface, dark ? .28 : .49)!,
      border: seed.withValues(alpha: dark ? .34 : .24),
    );
  }
}

class FlavorNoteChip extends StatelessWidget {
  const FlavorNoteChip({
    super.key,
    required this.note,
    this.onDeleted,
    this.onAdded,
    this.compact = false,
  }) : assert(onDeleted == null || onAdded == null);

  final String note;
  final bool compact;
  final VoidCallback? onDeleted;
  final VoidCallback? onAdded;

  static const _compactPadding = 7.0;
  static const _compactDot = 7.0;
  static const _compactSymbol = 16.0;
  static const _symbol = 18.0;
  static const _gap = 6.0;

  static TextStyle compactStyle(BuildContext context) =>
      Theme.of(context).textTheme.labelMedium!
          .copyWith(fontWeight: FontWeight.w600);

  static double compactInsets(String note) {
    const padding = 2 * (_compactPadding + 1);
    if (flavorNoteSymbol(note) != null) return padding + _compactSymbol + _gap;
    return flavorNoteGroup(note) == null
        ? padding
        : padding + _compactDot + _gap;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = AppLocalizations.of(context);
    final label = flavorNoteLabel(note, s);
    final group = flavorNoteGroup(note);
    final palette = group?.colors(scheme);
    final background = palette?.background ?? scheme.surfaceContainerLowest;
    final ink = palette?.ink ?? scheme.onSurfaceVariant;
    final style =
        (compact ? compactStyle(context) : theme.textTheme.labelLarge!)
            .copyWith(color: ink, fontWeight: FontWeight.w600);
    final border = BorderSide(color: palette?.border ?? scheme.outlineVariant);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(AppTheme.radiusSmall),
    );
    final symbol = flavorNoteSymbol(note);
    final marker = symbol != null
        ? MonochromeEmoji(symbol, size: compact ? _compactSymbol : _symbol)
        : group == null
        ? null
        : DecoratedBox(
            decoration: BoxDecoration(
              color: group.accent(scheme.brightness),
              shape: BoxShape.circle,
            ),
            child: SizedBox.square(dimension: compact ? _compactDot : 8),
          );
    if (onAdded != null) {
      return ActionChip(
        avatar: symbol == null
            ? Icon(Icons.add_rounded, size: 17, color: ink)
            : marker,
        label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
        labelStyle: style,
        backgroundColor: background,
        shape: shape,
        side: border,
        onPressed: onAdded,
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );
    }
    if (onDeleted != null) {
      return InputChip(
        avatar: marker == null ? null : Center(child: marker),
        avatarBoxConstraints: symbol == null
            ? const BoxConstraints.tightFor(width: 10, height: 16)
            : const BoxConstraints.tightFor(width: _symbol, height: _symbol),
        label: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
        labelStyle: style,
        backgroundColor: background,
        shape: shape,
        side: border,
        onDeleted: onDeleted,
        deleteIcon: Icon(Icons.close_rounded, size: 16, color: ink),
        deleteButtonTooltipMessage: s.flavorNoteRemove(label),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );
    }
    return Container(
      decoration: ShapeDecoration(
        color: background,
        shape: shape.copyWith(side: border),
      ),
      padding: EdgeInsets.symmetric(
        horizontal: compact ? _compactPadding : 9,
        vertical: compact ? 3 : 4,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (marker != null) ...[marker, const SizedBox(width: _gap)],
          Flexible(
            child: Text(
              label,
              style: style,
              maxLines: compact ? 1 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
            ),
          ),
        ],
      ),
    );
  }
}

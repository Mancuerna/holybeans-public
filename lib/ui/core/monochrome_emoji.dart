import 'package:flutter/material.dart';

/// Use the bundled outline font, even on phones with colour emoji.
/// The symbol occupies a fixed icon slot while the adjacent label scales.
class MonochromeEmoji extends StatelessWidget {
  const MonochromeEmoji(
    this.glyph, {
    super.key,
    required this.size,
    this.semanticLabel,
    this.onPrimary = false,
  });

  final String glyph;
  final double size;
  final String? semanticLabel;
  final bool onPrimary;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final color = onPrimary
        ? (dark ? const Color(0xff222222) : const Color(0xffeeeeee))
        : (dark ? const Color(0xffd0d0d0) : const Color(0xff505050));
    return Semantics(
      excludeSemantics: true,
      label: semanticLabel,
      child: SizedBox.square(
        dimension: size,
        child: FittedBox(
          child: Text(
            glyph,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              inherit: false,
              fontFamily: 'NotoEmoji',
              fontVariations: [FontVariation.weight(size < 17 ? 570 : 510)],
              fontSize: size,
              height: 1.04,
              color: color,
            ),
          ),
        ),
      ),
    );
  }
}

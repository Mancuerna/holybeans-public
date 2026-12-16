import 'package:flutter/material.dart';
import 'package:holybeans/data/database/app_database.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// The repeat action shares the equipment row, leaving the recipe full width.
class BrewCardEquipment extends StatelessWidget {
  const BrewCardEquipment({
    super.key,
    required this.brew,
    required this.espresso,
    required this.hidden,
    required this.onRepeat,
  });

  final Brew brew;
  final bool espresso;
  final Set<BrewParameter> hidden;
  final VoidCallback onRepeat;

  String? _visible(BrewParameter field, String? raw) {
    final value = raw?.trim();
    return hidden.contains(field) || value == null || value.isEmpty
        ? null
        : value;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurfaceVariant;
    final small = theme.textTheme.bodySmall!.copyWith(
      color: ink,
      fontSize: 12.5,
      height: 1.32,
      letterSpacing: 0,
    );
    final grinder = [
      if (brew.isPreGround)
        ?_visible(BrewParameter.grinder, s.preGround)
      else ...[
        ?_visible(BrewParameter.grinder, brew.grinderName),
        ?_visible(BrewParameter.grindSetting, brew.grindSetting),
      ],
    ].join(' · ');
    final water = _visible(BrewParameter.waterProfile, brew.waterProfileName);
    final profile = _visible(BrewParameter.profile, brew.profileName);

    Widget glyph(_Glyph shape) => CustomPaint(
      size: const Size.square(16),
      painter: _EquipmentPainter(shape, ink),
    );
    Widget fact(Widget icon, String label, String value, {TextStyle? style}) =>
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                value,
                style: style ?? small,
                semanticsLabel: '$label: $value',
              ),
            ),
          ],
        );

    final equipment = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 3,
      children: [
        fact(
          espresso
              ? Icon(Icons.coffee_outlined, size: 16, color: ink)
              : glyph(_Glyph.dripper),
          s.method,
          brew.methodName,
          style: small.copyWith(
            color: theme.colorScheme.onSurface,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (grinder.isNotEmpty) fact(glyph(_Glyph.grinder), s.grinder, grinder),
      ],
    );
    final repeat = Tooltip(
      message: s.repeatBrew,
      child: TextButton.icon(
        style: TextButton.styleFrom(
          foregroundColor: theme.colorScheme.primary,
          textStyle: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          minimumSize: const Size(0, 44),
        ),
        onPressed: onRepeat,
        icon: const Icon(Icons.replay_rounded, size: 17),
        label: Text(s.repeatBrew),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            if (box.maxWidth <
                198 * MediaQuery.textScalerOf(context).scale(14) / 14) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  equipment,
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: repeat,
                  ),
                ],
              );
            }
            return Row(
              children: [
                Expanded(child: equipment),
                const SizedBox(width: 6),
                repeat,
              ],
            );
          },
        ),
        if (water != null || profile != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 3),
            child: Wrap(
              spacing: 18,
              runSpacing: 4,
              children: [
                if (water != null)
                  fact(
                    Icon(Icons.water_drop_outlined, size: 16, color: ink),
                    s.waterProfile,
                    water,
                  ),
                if (profile != null)
                  fact(glyph(_Glyph.profile), s.profileName, profile),
              ],
            ),
          ),
      ],
    );
  }
}

enum _Glyph { dripper, grinder, profile }

/// Outline icons in the same 24-unit coordinate space as Material icons.
class _EquipmentPainter extends CustomPainter {
  const _EquipmentPainter(this.shape, this.ink);

  final _Glyph shape;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path();
    switch (shape) {
      case _Glyph.dripper:
        path
          ..moveTo(3, 4)
          ..lineTo(21, 4)
          ..lineTo(15, 15)
          ..lineTo(9, 15)
          ..close()
          ..moveTo(5, 15)
          ..lineTo(19, 15)
          ..moveTo(11, 18)
          ..lineTo(13, 18)
          ..moveTo(8, 21)
          ..lineTo(16, 21);
      case _Glyph.grinder:
        path
          ..moveTo(5, 3)
          ..lineTo(19, 3)
          ..lineTo(17, 9)
          ..lineTo(7, 9)
          ..close()
          ..addRect(const Rect.fromLTRB(7, 9, 17, 12))
          ..moveTo(13, 12)
          ..lineTo(13, 15)
          ..addRect(const Rect.fromLTRB(7, 15, 17, 21))
          ..moveTo(5, 6)
          ..lineTo(2, 6)
          ..lineTo(2, 21)
          ..lineTo(7, 21);
      case _Glyph.profile:
        path
          ..moveTo(3, 3)
          ..lineTo(3, 21)
          ..lineTo(21, 21)
          ..moveTo(5.5, 16.5)
          ..lineTo(8.5, 15)
          ..lineTo(10.5, 6)
          ..lineTo(14.3, 6)
          ..cubicTo(15.4, 9.8, 17.5, 12.5, 21, 14.5);
    }
    canvas.scale(size.width / 24);
    canvas.drawPath(
      path,
      Paint()
        ..color = ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_EquipmentPainter oldDelegate) =>
      shape != oldDelegate.shape || ink != oldDelegate.ink;
}

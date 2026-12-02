import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:holybeans/ui/year_review/year_review_story.dart';
import 'package:holybeans/ui/year_review/year_review_style.dart';

String? yearArtwork(YearStory story) => switch (story) {
  YearStory.intro || YearStory.finalCard => 'assets/rewind/espresso.webp',
  YearStory.origins || YearStory.returning => 'assets/rewind/cherries.webp',
  _ => null,
};

/// The artwork and masthead bleed to the edges of the live and shared cards.
class YearPosterHeader extends StatelessWidget {
  const YearPosterHeader({super.key, required this.year, required this.story});

  final int year;
  final YearStory story;

  @override
  Widget build(BuildContext context) {
    final artwork = yearArtwork(story);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ColoredBox(
          color: yearInk,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    'HOLYBEANS',
                    style: TextStyle(
                      color: yearPaper,
                      letterSpacing: 3,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  '$year',
                  style: yearHeadline(22).copyWith(color: yearLime),
                ),
              ],
            ),
          ),
        ),
        if (artwork != null)
          Image.asset(
            artwork,
            height: story == YearStory.intro ? 158 : 110,
            fit: BoxFit.cover,
            excludeFromSemantics: true,
          )
        else
          SizedBox(height: 60, child: CustomPaint(painter: _PrintStrip(story))),
      ],
    );
  }
}

class _PrintStrip extends CustomPainter {
  const _PrintStrip(this.story);
  final YearStory story;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final ink = Paint()..color = yearInk;
    final accent = Paint()
      ..color = switch (story) {
        YearStory.best => yearLilac,
        YearStory.rhythm => yearLime,
        _ => const Color(0xffff6745),
      };
    canvas.drawRect(Offset.zero & size, accent);
    switch (story) {
      case YearStory.best:
        for (double x = 0; x < size.width + 42; x += 74) {
          final star = Path();
          for (var i = 0; i < 24; i++) {
            final angle = math.pi * i / 12;
            final r = i.isEven ? 44.0 : 20.0;
            final p =
                Offset(x, size.height / 2) +
                Offset(math.cos(angle), math.sin(angle)) * r;
            if (i == 0) {
              star.moveTo(p.dx, p.dy);
            } else {
              star.lineTo(p.dx, p.dy);
            }
          }
          canvas.drawPath(star..close(), ink);
        }
      case YearStory.method || YearStory.rhythm:
        ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = 6;
        for (double x = -96; x < size.width + 96; x += 18) {
          final wave = Path()
            ..moveTo(x, -6)
            ..cubicTo(x + 95, 10, x - 65, 50, x + 38, size.height + 8);
          canvas.drawPath(wave, ink);
        }
      default:
        canvas.skew(-.42, 0);
        for (var row = 0; row < 3; row++) {
          for (double x = row.isEven ? 0 : -20; x < size.width + 44; x += 40) {
            canvas.drawRect(Rect.fromLTWH(x, row * 20, 20, 20), ink);
          }
        }
    }
  }

  @override
  bool shouldRepaint(_PrintStrip oldDelegate) => oldDelegate.story != story;
}

import 'package:flutter/material.dart';

const yearInk = Color(0xff2a1826);
const yearPaper = Color(0xfffff6e8);
const yearWine = Color(0xff782b45);
const yearLime = Color(0xffdeef54);
const yearLilac = Color(0xffc7a6fa);

TextStyle yearHeadline(double size) => TextStyle(
  fontFamily: 'PlexCondensed',
  fontWeight: FontWeight.w700,
  fontSize: size,
  height: 1.02,
  letterSpacing: -1,
  color: yearInk,
);

class YearMetric extends StatelessWidget {
  const YearMetric({super.key, required this.value, required this.label});
  final String value;
  final String label;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(value, style: yearHeadline(48)),
      Text(label, style: const TextStyle(color: yearInk, fontSize: 15)),
    ],
  );
}

class YearBadge extends StatelessWidget {
  const YearBadge(this.text, {super.key, this.filled = false});
  final String text;
  final bool filled;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: filled ? yearInk : yearPaper.withValues(alpha: .65),
      border: Border.all(color: yearInk, width: 1.2),
      borderRadius: BorderRadius.circular(6),
    ),
    child: Text(
      text,
      style: TextStyle(
        fontFamily: 'Plex',
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: filled ? yearPaper : yearInk,
      ),
    ),
  );
}

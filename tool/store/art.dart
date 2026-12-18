// The same landscape frames the screenshots and the Play feature graphic.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

const cream = Color(0xfffff3d9);
const pine = Color(0xff103f35);
const gold = Color(0xffffb942);
const cherry = Color(0xffa02b33);

void label(
  Canvas canvas,
  String text,
  Offset centre,
  double size,
  Color ink, {
  double spacing = -1,
  double maxWidth = 980,
}) {
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        fontFamily: 'Plex',
        fontSize: size,
        height: 1,
        color: ink,
        letterSpacing: spacing,
        fontWeight: FontWeight.w700,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  if (painter.width > maxWidth) {
    throw StateError('Headline is too wide: $text');
  }
  painter.paint(canvas, centre - painter.size.center(Offset.zero));
  painter.dispose();
}

Paint stroke(Color color, double width) => Paint()
  ..style = PaintingStyle.stroke
  ..strokeCap = StrokeCap.round
  ..strokeWidth = width
  ..color = color;

void hills(Canvas c, double height, bool reverse) {
  c.save();
  if (reverse) {
    c.translate(1080, 0);
    c.scale(-1, 1);
  }
  for (final (y, slope, color) in [
    (0.0, 120.0, const Color(0xffef9c54)),
    (122.0, -104.0, const Color(0xffb5ba65)),
    (180.0, 140.0, const Color(0xff588354)),
    (320.0, -160.0, const Color(0xff20604c)),
    (430.0, 100.0, pine),
  ]) {
    final path = Path()
      ..moveTo(0, y)
      ..cubicTo(420, y - slope, 740, y + 2 * slope, 1080, y + slope);
    c.drawPath(
      Path.from(path)
        ..lineTo(1080, height)
        ..lineTo(0, height)
        ..close(),
      Paint()..color = color,
    );
    if (color == pine) {
      for (var i = 1; i < 9; i++) {
        c.drawPath(
          path.shift(Offset(0, 16.0 * i * i)),
          stroke(const Color(0xff235748), 5),
        );
      }
    }
  }
  c.restore();
}

Future<ui.Image> finish(
  ui.PictureRecorder recorder,
  int width,
  int height,
) async {
  final picture = recorder.endRecording();
  final result = await picture.toImage(width, height);
  picture.dispose();
  return result;
}

Future<ui.Image> poster(ui.Image page, int index, String title) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final sky = [
    cream,
    const Color(0xffffd8bd),
    const Color(0xffffdc8d),
    const Color(0xffe6edce),
    cream,
  ][index - 1];
  canvas.drawColor(sky, BlendMode.src);
  canvas.drawCircle(
    Offset(index.isOdd ? 970 : 110, 415),
    174,
    Paint()..color = gold,
  );
  canvas.save();
  canvas.translate(0, 430);
  hills(canvas, 1500, index.isEven);
  canvas.restore();
  label(canvas, 'HolyBeans', const Offset(540, 74), 44, cherry);
  label(canvas, title, const Offset(540, 177), 88, pine, spacing: -3);
  const surface = Rect.fromLTWH(90, 275, 900, 1569);
  final crop = RRect.fromRectAndRadius(surface, const Radius.circular(46));
  canvas.drawShadow(Path()..addRRect(crop), Colors.black, 26, false);
  canvas.clipRRect(crop);
  canvas.drawImageRect(
    page,
    Offset.zero & Size(page.width.toDouble(), page.height.toDouble()),
    surface,
    Paint()..filterQuality = FilterQuality.high,
  );
  return finish(recorder, 1080, 1920);
}

Future<ui.Image> banner(bool es) {
  final recorder = ui.PictureRecorder();
  final c = Canvas(recorder);
  c.drawColor(cream, BlendMode.src);
  c.drawCircle(const Offset(743, 253), 154, Paint()..color = gold);
  c.drawOval(const Rect.fromLTWH(656, 65, 174, 31), stroke(cherry, 8));
  c.save();
  c.translate(0, 302);
  c.scale(1, 0.36);
  hills(c, 560, false);
  c.restore();
  label(c, 'HolyBeans', const Offset(308, 178), 95, pine, spacing: -4);
  label(
    c,
    es ? 'Tu diario de café' : 'Your coffee journal',
    const Offset(308, 257),
    36,
    cherry,
  );
  c.drawOval(const Rect.fromLTWH(581, 370, 334, 55), Paint()..color = pine);
  c.drawOval(const Rect.fromLTWH(597, 360, 301, 43), Paint()..color = cream);
  c.drawOval(const Rect.fromLTWH(812, 244, 99, 81), stroke(cherry, 23));
  c.drawPath(
    Path()
      ..moveTo(620, 228)
      ..lineTo(866, 228)
      ..quadraticBezierTo(866, 386, 743, 386)
      ..quadraticBezierTo(620, 386, 620, 228),
    Paint()..color = cherry,
  );
  c.drawOval(const Rect.fromLTWH(620, 201, 246, 54), Paint()..color = cream);
  c.drawOval(
    const Rect.fromLTWH(634, 216, 218, 34),
    Paint()..color = const Color(0xff45231d),
  );
  for (final x in [707.0, 743.0, 779.0]) {
    c.drawPath(
      Path()
        ..moveTo(x, 210)
        ..cubicTo(x + 32, 176, x - 30, 163, x, 125),
      stroke(cream, 11),
    );
  }
  // A glint on the rim and the glazed side of the cup.
  c.drawPath(
    Path()
      ..moveTo(646, 264)
      ..quadraticBezierTo(652, 309, 688, 334),
    stroke(const Color(0xffde6251), 12),
  );
  return finish(recorder, 1024, 500);
}

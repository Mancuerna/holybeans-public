import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

class ChristmasSnow extends StatefulWidget {
  const ChristmasSnow({
    super.key,
    required this.child,
    this.now = DateTime.now,
  });

  final Widget child;
  final DateTime Function() now;

  @override
  State<ChristmasSnow> createState() => _ChristmasSnowState();
}

class _ChristmasSnowState extends State<ChristmasSnow>
    with WidgetsBindingObserver {
  Timer? boundary;
  Timer? snowfall;
  final frame = ValueNotifier<int>(0);
  bool reduceMotion = false;
  late bool visible;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    visible = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    reduceMotion = MediaQuery.disableAnimationsOf(context);
    _refresh();
  }

  void _refresh() {
    boundary?.cancel();
    snowfall?.cancel();
    snowfall = null;
    if (!visible || reduceMotion) return;
    final now = widget.now();
    final inSeason = now.month == 12 || (now.month == 1 && now.day <= 6);
    if (inSeason) {
      snowfall = Timer.periodic(const Duration(milliseconds: 40), (timer) {
        frame.value = timer.tick;
      });
    }
    final next = inSeason
        ? DateTime(now.year + (now.month == 12 ? 1 : 0), 1, 7)
        : DateTime(now.year, 12);
    boundary = Timer(next.difference(now), () => setState(_refresh));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    setState(() {
      visible = state == AppLifecycleState.resumed;
      _refresh();
    });
  }

  @override
  void dispose() {
    boundary?.cancel();
    snowfall?.cancel();
    frame.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      if (snowfall != null)
        Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _SnowPainter(frame, Theme.of(context).brightness),
              ),
            ),
          ),
        ),
    ],
  );
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.frame, this.brightness) : super(repaint: frame);

  final ValueNotifier<int> frame;
  final Brightness brightness;

  static final shape = _makeFlake();

  static Path _makeFlake() {
    final path = Path();
    for (var arm = 0; arm < 6; arm++) {
      final angle = arm * math.pi / 3;
      final x = math.cos(angle);
      final y = math.sin(angle);
      path
        ..moveTo(0, 0)
        ..lineTo(x, y)
        ..moveTo(.55 * x, .55 * y)
        ..relativeLineTo(.12 * x - .24 * y, .12 * y + .24 * x)
        ..moveTo(.55 * x, .55 * y)
        ..relativeLineTo(.12 * x + .24 * y, .12 * y - .24 * x);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .20
      ..color = brightness == Brightness.dark
          ? const Color(0x66E2F2FF)
          : const Color(0x62809BAC);
    final seconds = frame.value * .04;
    final count = (size.width / 26).round().clamp(10, 36);
    for (var i = 0; i < count; i++) {
      final x = ((i + .5) * .618034 % 1) * size.width;
      final span = size.height + 16;
      final y = ((i * .414214 % 1) * span + seconds * (16 + i % 11)) % span;
      canvas.save();
      canvas.translate(x + 9 * math.sin(seconds * .45 + i), y - 8);
      canvas.rotate(i + seconds * .12);
      canvas.scale(3.0 + i % 4);
      canvas.drawPath(shape, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) =>
      brightness != oldDelegate.brightness || frame != oldDelegate.frame;
}

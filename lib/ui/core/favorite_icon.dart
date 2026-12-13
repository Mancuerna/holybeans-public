import 'dart:math' as math;

import 'package:flutter/material.dart';

/// One small beat when a favorite is added, never on opening its details.
class FavoriteIcon extends StatefulWidget {
  const FavoriteIcon({super.key, required this.selected});

  final bool selected;

  @override
  State<FavoriteIcon> createState() => _FavoriteIconState();
}

class _FavoriteIconState extends State<FavoriteIcon>
    with SingleTickerProviderStateMixin {
  late final _beat = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) _beat.reset();
  }

  @override
  void didUpdateWidget(FavoriteIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.selected) {
      _beat.reset();
    } else if (!oldWidget.selected && !_reduceMotion) {
      _beat.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _beat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.selected) return const Icon(Icons.favorite_border_rounded);
    return AnimatedBuilder(
      animation: _beat,
      child: const Icon(Icons.favorite_rounded),
      builder: (context, child) => Transform.scale(
        scale:
            1 + .14 * math.sin(math.pi * Curves.easeOut.transform(_beat.value)),
        child: child,
      ),
    );
  }
}

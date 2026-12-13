import 'package:flutter/material.dart';

/// A saved plot can be well below the fold. Wait for it to come into view
/// before tracing the lines, then stop listening to the sheet's scroll.
class CurveReveal extends StatefulWidget {
  const CurveReveal({super.key, required this.builder});

  final Widget Function(Animation<double> progress) builder;

  @override
  State<CurveReveal> createState() => _CurveRevealState();
}

class _CurveRevealState extends State<CurveReveal>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  ScrollableState? _scrollable;
  ScrollPosition? _position;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _stopWatching();
    if (MediaQuery.disableAnimationsOf(context)) {
      _progress.value = 1;
    } else if (_progress.isDismissed) {
      _scrollable = Scrollable.maybeOf(context, axis: Axis.vertical);
      _position = _scrollable?.position;
      _position?.addListener(_checkVisibility);
      _checkVisibility();
    }
  }

  void _stopWatching() {
    _position?.removeListener(_checkVisibility);
    _position = null;
    _scrollable = null;
  }

  @override
  void didUpdateWidget(CurveReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Content above the plot can change height without a scroll.
    if (_progress.isDismissed) _checkVisibility();
  }

  void _checkVisibility() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_progress.isDismissed) return;
      final viewport = _scrollable?.context.findRenderObject() as RenderBox?;
      if (viewport != null) {
        final plot = context.findRenderObject()! as RenderBox;
        final origin = plot.localToGlobal(Offset.zero, ancestor: viewport);
        final visible = (origin & plot.size).intersect(
          Offset.zero & viewport.size,
        );
        if (visible.height < plot.size.height * .15) return;
      }
      _stopWatching();
      _progress.forward();
    });
  }

  @override
  void dispose() {
    _stopWatching();
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_progress);
}

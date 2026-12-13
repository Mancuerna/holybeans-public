import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// The four main tabs: Home, Beans, Brews and Equipment.
class JournalNavigationBar extends StatefulWidget {
  const JournalNavigationBar({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final int selected;
  final ValueChanged<int> onSelected;

  @override
  State<JournalNavigationBar> createState() => _JournalNavigationBarState();
}

class _JournalNavigationBarState extends State<JournalNavigationBar>
    with SingleTickerProviderStateMixin {
  late final _steam = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 850),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) _steam.reset();
  }

  @override
  void didUpdateWidget(JournalNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected == 1 && widget.selected != 1) _steam.reset();
  }

  @override
  void dispose() {
    _steam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return NavigationBar(
      selectedIndex: widget.selected,
      onDestinationSelected: (index) {
        if (index == 1 && !reduceMotion) _steam.forward(from: 0);
        widget.onSelected(index);
      },
      destinations: [
        NavigationDestination(
          icon: const Icon(Icons.home_outlined),
          selectedIcon: const Icon(Icons.home_rounded),
          label: s.navHome,
        ),
        NavigationDestination(
          icon: const Icon(Icons.coffee_outlined),
          selectedIcon: Stack(
            clipBehavior: Clip.none,
            children: [
              const Icon(Icons.coffee_rounded),
              Positioned(
                top: -14,
                left: 0,
                right: 0,
                height: 16,
                child: CustomPaint(
                  key: const ValueKey('beans-steam'),
                  painter: _SteamPainter(
                    _steam,
                    Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          label: s.navBeans,
        ),
        NavigationDestination(
          icon: const Icon(Icons.history_rounded),
          label: s.navHistory,
        ),
        NavigationDestination(
          icon: const Icon(Icons.coffee_maker_outlined),
          selectedIcon: const Icon(Icons.coffee_maker_rounded),
          label: s.equipment,
        ),
      ],
    );
  }
}

class _SteamPainter extends CustomPainter {
  _SteamPainter(this.progress, this.color) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    for (final side in [-1, 1]) {
      final t = (progress.value - (side < 0 ? 0 : 0.13)) / 0.87;
      if (t <= 0 || t >= 1) continue;
      final rise = Curves.easeOut.transform(t);
      final x = size.width / 2 - 1 + side * (2.4 + rise);
      final y = size.height - 7 * t;
      final h = 2 + (side < 0 ? 7 : 5) * rise;
      final path = Path()
        ..moveTo(x, y)
        ..cubicTo(x + 3, y - h * .4, x - 3, y - h * .6, x, y - h);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 1.5
          ..color = color.withValues(
            alpha: 0.8 * (1 - t) * (4 * t).clamp(0, 1),
          ),
      );
    }
  }

  @override
  bool shouldRepaint(_SteamPainter old) =>
      old.color != color || old.progress != progress;
}

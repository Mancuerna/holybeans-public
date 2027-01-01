import 'dart:math' as math;

import 'package:flutter/material.dart';

/// The same live guide and controls, arranged for a sideways phone.
class ProfileGuideMonitor extends StatelessWidget {
  const ProfileGuideMonitor({
    super.key,
    required this.back,
    required this.clock,
    required this.buttons,
    required this.minimize,
    required this.charts,
    required this.readouts,
  });

  final Widget back;
  final Widget clock;
  final Widget buttons;
  final Widget minimize;
  final List<Widget> charts;
  final List<Widget> readouts;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: LayoutBuilder(
      builder: (context, bounds) {
        // Like BrewMonitor, support portrait lock without rotating the form.
        final rotate = bounds.maxHeight > bounds.maxWidth;
        final size = rotate ? bounds.biggest.flipped : bounds.biggest;
        final width = math.max(560.0, size.width);
        Widget controls(Widget child) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width * .33, maxHeight: 64),
          child: FittedBox(fit: BoxFit.scaleDown, child: child),
        );
        return RotatedBox(
          quarterTurns: rotate ? 1 : 0,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: width,
              height: math.max(288, size.height),
              child: Column(
                children: [
                  SizedBox(
                    height: 64,
                    child: Row(
                      children: [
                        controls(back),
                        Expanded(
                          child: FittedBox(fit: BoxFit.scaleDown, child: clock),
                        ),
                        controls(buttons),
                        minimize,
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              children: [
                                for (final chart in charts)
                                  Expanded(child: chart),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          SizedBox(
                            width: (width * .38).clamp(240, 340),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SizedBox(
                                width: 320,
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: readouts,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

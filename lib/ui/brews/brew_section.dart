import 'package:flutter/material.dart';
import 'package:holybeans/ui/brews/brew_form_model.dart';
import 'package:holybeans/ui/scale/scale_compact.dart';

/// With a paired scale, a weight field gets a button taking its reading.
Widget? brewScaleFill(
  BrewFormModel model,
  TextEditingController field,
  String key,
) => switch (model.scaleSession) {
  final session? => ScaleFillButton(
    key: ValueKey(key),
    scale: session.scale,
    onUse: (grams) => model.draft.fillWeight(field, grams),
  ),
  null => null,
};

class BrewSection extends StatelessWidget {
  const BrewSection(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 20,
    children: children,
  );
}

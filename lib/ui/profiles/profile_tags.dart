import 'package:flutter/material.dart';
import 'package:holybeans/domain/extraction_profile.dart';
import 'package:holybeans/l10n/app_localizations.dart';

class ProfileTags {
  const ProfileTags({this.style = '', this.roast = '', this.drink = ''});

  factory ProfileTags.fromProfile(ExtractionProfile profile) => ProfileTags(
    style: profile.style,
    roast: profile.roast,
    drink: profile.drink,
  );

  final String style;
  final String roast;
  final String drink;

  int get count => [style, roast, drink].where((tag) => tag.isNotEmpty).length;

  bool matches(ExtractionProfile profile) {
    bool match(String selected, String value) =>
        selected.isEmpty ||
        selected.toLowerCase() == value.trim().toLowerCase();
    // Older profiles used short roast names such as "Medium".
    return match(style, profile.style) &&
        (match(roast, profile.roast) ||
            match(roast, '${profile.roast.trim()} Roast')) &&
        match(drink, profile.drink);
  }
}

class ProfileTagPicker extends StatelessWidget {
  const ProfileTagPicker({
    super.key,
    required this.tags,
    required this.onChanged,
  });

  final ProfileTags tags;
  final ValueChanged<ProfileTags> onChanged;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    Widget category(
      String label,
      List<String> options,
      String current,
      ValueChanged<String> select,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        Text(label, style: Theme.of(context).textTheme.titleSmall),
        Wrap(
          spacing: 8,
          children: [
            // Keep a custom value from an older profile until it is replaced.
            for (final tag in [
              ...options,
              if (current.isNotEmpty && !options.contains(current)) current,
            ])
              ChoiceChip(
                label: Text(tag),
                selected: current == tag,
                onSelected: (selected) => select(selected ? tag : ''),
              ),
          ],
        ),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        category(
          s.methodStyle,
          const [
            'Modern',
            'Traditional',
            'Lever',
            'Blooming',
            'Soup',
            'Turbo',
            'Filter-ish',
          ],
          tags.style,
          (value) => onChanged(
            ProfileTags(style: value, roast: tags.roast, drink: tags.drink),
          ),
        ),
        category(
          s.roastLevel,
          const ['Light Roast', 'Medium Roast', 'Dark Roast'],
          tags.roast,
          (value) => onChanged(
            ProfileTags(style: tags.style, roast: value, drink: tags.drink),
          ),
        ),
        category(
          s.profileDrink,
          const ['Espresso', 'Milk Drinks', 'Iced/Cold'],
          tags.drink,
          (value) => onChanged(
            ProfileTags(style: tags.style, roast: tags.roast, drink: value),
          ),
        ),
      ],
    );
  }
}

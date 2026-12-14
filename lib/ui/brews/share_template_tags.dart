import 'package:flutter/material.dart';
import 'package:holybeans/domain/brew_parameters.dart';
import 'package:holybeans/domain/share_template.dart';
import 'package:holybeans/domain/text_suggestions.dart';
import 'package:holybeans/l10n/app_localizations.dart';
import 'package:holybeans/ui/core/brew_parameter_labels.dart';

String templateTagLabel(AppLocalizations s, String tag) => switch (tag) {
  'country_flag' => s.shareTemplateCountryFlag,
  'days_from_roast' => s.daysFromRoast,
  _ => shareTemplateTags[tag]!.label(s),
};

class TemplateTagPicker extends StatefulWidget {
  const TemplateTagPicker({
    super.key,
    required this.values,
    required this.focus,
    required this.onInsert,
    required this.style,
  });

  final Map<String, String> values;
  final FocusNode focus;
  final ValueChanged<String> onInsert;
  final ShareTemplateStyle style;

  @override
  State<TemplateTagPicker> createState() => _TemplateTagPickerState();
}

class _TemplateTagPickerState extends State<TemplateTagPicker> {
  final search = TextEditingController();
  BrewParameterGroup? group;

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  List<String> _matches(AppLocalizations s, String query) {
    if (query.isNotEmpty) {
      return [
        for (final key in shareTemplateTags.keys)
          if (foldSuggestion('${templateTagLabel(s, key)} <$key>')
              .contains(query))
            key,
      ];
    }
    if (group == null) {
      return [
        'coffee',
        'dose',
        widget.style == ShareTemplateStyle.espresso ? 'beverage' : 'water',
        'time',
        'ratio',
        'brew_temp',
        'country_flag',
        'country',
        'notes',
      ];
    }
    return [
      for (final entry in shareTemplateTags.entries)
        if ((entry.value?.group ?? BrewParameterGroup.coffee) == group)
          entry.key,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final query = foldSuggestion(search.text);
    final tags = _matches(s, query);
    return Column(
      children: [
        TextField(
          key: const ValueKey('template-tag-search'),
          controller: search,
          focusNode: widget.focus,
          onChanged: (_) => setState(() {}),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: s.shareTemplateTagSearch,
            prefixIcon: const Icon(Icons.search),
            isDense: true,
            filled: true,
            fillColor: theme.colorScheme.surfaceContainerLow,
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(28),
              borderSide: BorderSide(
                color: theme.colorScheme.primary,
                width: 2,
              ),
            ),
            enabledBorder: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(28)),
              borderSide: BorderSide.none,
            ),
            suffixIcon: search.text.isEmpty
                ? null
                : IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .deleteButtonTooltip,
                    onPressed: () => setState(search.clear),
                    icon: const Icon(Icons.close),
                  ),
          ),
        ),
        if (query.isEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final item in [null, ...BrewParameterGroup.values])
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      showCheckmark: false,
                      label: Text(item?.label(s) ?? s.shareTemplateBasics),
                      selected: item == group,
                      onSelected: (_) => setState(() => group = item),
                    ),
                  ),
              ],
            ),
          ),
        Expanded(
          child: tags.isEmpty
              ? Center(child: Text(s.shareTemplateTagEmpty))
              : ListView.separated(
                  key: ValueKey((group, query)),
                  primary: false,
                  itemCount: tags.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final tag = tags[index];
                    final value = widget.values[tag];
                    return InkWell(
                      key: ValueKey('template-tag-$tag'),
                      onTap: () => widget.onInsert(tag),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: 8,
                          horizontal: 6,
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    templateTagLabel(s, tag),
                                    style: theme.textTheme.titleSmall,
                                  ),
                                  Text(
                                    '<$tag>',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              flex: 2,
                              child: Text(
                                value == null || value.trim().isEmpty
                                    ? '—'
                                    : value,
                                textAlign: TextAlign.end,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(Icons.add, color: theme.colorScheme.primary),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

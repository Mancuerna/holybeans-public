import 'package:flutter/material.dart';
import 'package:holybeans/domain/share_template.dart';

class TemplateTextController extends TextEditingController {
  TemplateTextController(String text, {required this.allowedTags})
    : super.fromValue(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        ),
      );

  final Set<String> allowedTags;

  static final _partial = RegExp(r'<([a-zA-Z0-9_]*)$');

  String? get partialTag {
    if (!selection.isValid || !selection.isCollapsed) return null;
    final start = selection.start;
    if (start < text.length && RegExp('[a-zA-Z0-9_>]').hasMatch(text[start])) {
      return null;
    }
    return _partial.firstMatch(text.substring(0, start))?.group(1);
  }

  TextSelection get _range => selection.isValid
      ? selection
      : TextSelection.collapsed(offset: text.length);

  bool insertTag(String key) {
    assert(allowedTags.contains(key));
    final range = _range;
    final prefix = partialTag;
    final start = prefix == null
        ? range.start
        : range.start - prefix.length - 1;
    final end = range.end;
    // Keep literal punctuation and Markdown intact, but separate adjacent words.
    final separate = range.isCollapsed && prefix == null;
    final before =
        separate &&
        start > 0 &&
        RegExp(r'[\p{L}\p{N}>.!?]', unicode: true).hasMatch(text[start - 1]);
    final after =
        separate &&
        end < text.length &&
        RegExp(r'[\p{L}\p{N}<]', unicode: true).hasMatch(text[end]);
    final token = '${before ? ' ' : ''}<$key>${after ? ' ' : ''}';
    return _replace(
      start,
      end,
      token,
      TextSelection.collapsed(offset: start + token.length),
    );
  }

  bool format(String marker) {
    final range = _range;
    final start = range.start;
    final end = range.end;
    final content = text.substring(start, end);
    // Whitespace inside delimiters disables formatting. Keep it outside
    // and leave empty lines alone when formatting a multi-line selection.
    final formatted = range.isCollapsed
        ? '$marker$marker'
        : content
              .split('\n')
              .map((line) {
                final trimmed = line.trim();
                return trimmed.isEmpty
                    ? line
                    : line.replaceFirst(trimmed, '$marker$trimmed$marker');
              })
              .join('\n');
    if (formatted == content) return true;
    return _replace(
      start,
      end,
      formatted,
      TextSelection(
        baseOffset: start + formatted.indexOf(marker) + marker.length,
        extentOffset: start + formatted.lastIndexOf(marker),
      ),
    );
  }

  bool _replace(int start, int end, String replacement, TextSelection next) {
    final result = text.replaceRange(start, end, replacement);
    if (result.length > 8000) return false;
    value = TextEditingValue(text: result, selection: next);
    return true;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    if (withComposing && !value.composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final colors = Theme.of(context).colorScheme;
    final spans = <TextSpan>[];
    var start = 0;
    for (final match in TemplateEngine.tagPattern.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(text: text.substring(start, match.start)));
      }
      final known = allowedTags.contains(match[1]);
      spans.add(
        TextSpan(
          text: match[0],
          style: TextStyle(
            color: known ? colors.onPrimaryContainer : colors.onErrorContainer,
            backgroundColor: known
                ? colors.primaryContainer
                : colors.errorContainer,
            decoration: known ? null : TextDecoration.underline,
          ),
        ),
      );
      start = match.end;
    }
    spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(style: style, children: spans);
  }
}

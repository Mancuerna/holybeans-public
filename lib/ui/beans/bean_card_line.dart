import 'package:flutter/material.dart';
import 'package:holybeans/l10n/app_localizations.dart';

/// Only overflowing lines take horizontal drags away from the card actions.
/// At large text sizes, let the user read the whole field without scrolling.
class BeanCardLine extends StatelessWidget {
  const BeanCardLine(
    this.value, {
    super.key,
    required this.style,
    this.label,
    this.suffix,
    this.process = false,
  });

  static final _breaks = RegExp(r'[\r\n]+');
  final String value;
  final TextStyle style;
  final String? label;
  final TextSpan? suffix;
  final bool process;

  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final content = process ? value : value.replaceAll(_breaks, ' ');
    final span = TextSpan(
      text: content,
      style: MediaQuery.boldTextOf(context)
          ? style.copyWith(fontWeight: FontWeight.bold)
          : style,
      children: suffix == null ? null : [suffix!],
    );
    final text = suffix != null
        ? Text.rich(span)
        : Text(
            content,
            style: style,
            semanticsLabel: label == null ? null : '$label: $value',
          );
    if (scaler.scale(14) >= 21) return text;
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: span,
          textDirection: Directionality.of(context),
          textScaler: scaler,
          locale: Localizations.localeOf(context),
          maxLines: process ? 2 : 1,
        )..layout(maxWidth: process ? box.maxWidth : double.infinity);
        final overflows = process
            ? painter.didExceedMaxLines
            : painter.width > box.maxWidth;
        painter.dispose();
        if (!overflows) return text;
        if (process) return _LongProcess(key: ValueKey(value), text: text);
        return _SlidingLine(key: ValueKey(span.toPlainText()), text: text);
      },
    );
  }
}

class _SlidingLine extends StatefulWidget {
  const _SlidingLine({super.key, required this.text});
  final Text text;

  @override
  State<_SlidingLine> createState() => _SlidingLineState();
}

class _SlidingLineState extends State<_SlidingLine> {
  final _scroll = ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    return AnimatedBuilder(
      animation: _scroll,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        controller: _scroll,
        child: widget.text,
      ),
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (bounds) {
          final position = _scroll.position;
          const solid = Colors.black;
          return LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [
              position.extentBefore > 0 ? Colors.transparent : solid,
              solid,
              solid,
              position.extentAfter > 0 ? Colors.transparent : solid,
            ],
            stops: const [0, .1, .9, 1],
          ).createShader(bounds, textDirection: direction);
        },
        child: child,
      ),
    );
  }
}

class _LongProcess extends StatefulWidget {
  const _LongProcess({super.key, required this.text});
  final Text text;

  @override
  State<_LongProcess> createState() => _LongProcessState();
}

class _LongProcessState extends State<_LongProcess> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context);
    return Semantics(
      button: true,
      expanded: _expanded,
      onTapHint: _expanded ? s.showLess : s.showMore,
      child: InkWell(
        onTap: () => setState(() => _expanded = !_expanded),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _expanded
                  ? widget.text
                  : Text(
                      widget.text.data!,
                      semanticsLabel: widget.text.semanticsLabel,
                      style: widget.text.style,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
            Icon(_expanded ? Icons.expand_less : Icons.expand_more, size: 20),
          ],
        ),
      ),
    );
  }
}

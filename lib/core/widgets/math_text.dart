import 'package:flutter/material.dart';
import 'package:flutter_math_fork/flutter_math.dart';

import '../text/math_format.dart';

/// Text with real math: LaTeX between `$…$` (inline) or `$$…$$` (its own
/// centred line) is drawn as a formula (flutter_math_fork) — fractions,
/// roots, powers, vectors — and everything else as normal text (through
/// [cleanMathForDisplay], which also turns stray LaTeX into symbols). A
/// formula it can't read falls back to symbols. Formulas stay left-to-right
/// inside Arabic text. Drop-in for `Text(cleanMathForDisplay(s), …)`.
class MathText extends StatelessWidget {
  const MathText(
    this.text, {
    this.style,
    this.textAlign,
    this.maxLines,
    this.overflow,
    this.textDirection,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final TextDirection? textDirection;

  @override
  Widget build(BuildContext context) {
    final List<MathPart> parts = splitMath(text);
    if (!parts.any((p) => p.kind != MathPartKind.text)) {
      return Text(
        cleanMathForDisplay(text),
        style: style,
        textAlign: textAlign,
        maxLines: maxLines,
        overflow: overflow,
        textDirection: textDirection,
      );
    }
    final TextStyle effective = DefaultTextStyle.of(context).style.merge(style);

    // Lines of inline content, cut by display formulas.
    final List<Widget> blocks = [];
    List<InlineSpan> line = [];
    void flush() {
      if (line.isEmpty) return;
      blocks.add(
        Text.rich(
          TextSpan(children: line),
          style: style,
          textAlign: textAlign,
          maxLines: maxLines,
          overflow: overflow,
          textDirection: textDirection,
        ),
      );
      line = [];
    }

    for (final MathPart p in parts) {
      switch (p.kind) {
        case MathPartKind.text:
          line.add(TextSpan(text: cleanMathForDisplay(p.value)));
        case MathPartKind.inline:
          line.add(
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: _Formula(tex: p.value, style: effective, display: false),
            ),
          );
        case MathPartKind.display:
          flush();
          blocks.add(
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Center(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child:
                      _Formula(tex: p.value, style: effective, display: true),
                ),
              ),
            ),
          );
      }
    }
    flush();
    if (blocks.length == 1) return blocks.first;
    return Column(
      crossAxisAlignment: switch (textAlign) {
        TextAlign.center => CrossAxisAlignment.center,
        _ => CrossAxisAlignment.stretch,
      },
      mainAxisSize: MainAxisSize.min,
      children: blocks,
    );
  }
}

class _Formula extends StatelessWidget {
  const _Formula({
    required this.tex,
    required this.style,
    required this.display,
  });

  final String tex;
  final TextStyle style;
  final bool display;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Math.tex(
        tex,
        mathStyle: display ? MathStyle.display : MathStyle.text,
        textStyle: TextStyle(fontSize: style.fontSize, color: style.color),
        onErrorFallback: (_) => Text(cleanMathForDisplay(tex), style: style),
      ),
    );
  }
}

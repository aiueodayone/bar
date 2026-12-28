import 'package:flutter/material.dart';

/// メモの入力欄用。1行目(一覧の見出しになる行)だけを大きく太く表示する。
/// 見出しと本文で欄を分けなくても、どこまでが見出しかが書きながら分かる。
class MemoTextController extends TextEditingController {
  MemoTextController({super.text});

  static const TextStyle _heading = TextStyle(
    fontSize: 21,
    fontWeight: FontWeight.w700,
    height: 1.5,
  );

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final text = value.text;
    final firstBreak = text.indexOf('\n');
    final headingEnd = firstBreak < 0 ? text.length : firstBreak;
    final headingStyle = style?.merge(_heading) ?? _heading;

    // かな漢字変換中の文字には下線を引く(標準の入力欄と同じ見た目)。
    final composing = value.composing;
    final showComposing =
        withComposing && value.isComposingRangeValid && !composing.isCollapsed;
    const underline = TextStyle(decoration: TextDecoration.underline);

    final cuts = <int>{
      0,
      headingEnd,
      text.length,
      if (showComposing) composing.start,
      if (showComposing) composing.end,
    }.toList()..sort();

    final children = <TextSpan>[];
    for (var i = 0; i + 1 < cuts.length; i++) {
      final start = cuts[i];
      final end = cuts[i + 1];
      var segmentStyle = start < headingEnd ? headingStyle : style;
      if (showComposing && start >= composing.start && end <= composing.end) {
        segmentStyle = segmentStyle?.merge(underline) ?? underline;
      }
      children.add(
        TextSpan(text: text.substring(start, end), style: segmentStyle),
      );
    }
    return TextSpan(style: style, children: children);
  }
}

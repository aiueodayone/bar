import 'package:flutter/services.dart';

/// 箇条書きの行で改行したとき、次の行にも同じ記号を入れる。
///
/// - 「・」「- 」「* 」「• 」で始まる行: 次の行も同じ記号で始める
/// - 「1. 」「1) 」で始まる行: 次の行は番号を1つ進める
/// - 記号だけで中身が空の行で改行: その記号を消して箇条書きを終える
class BulletContinuationFormatter extends TextInputFormatter {
  const BulletContinuationFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    return continueBullet(oldValue, newValue);
  }
}

/// 行頭の字下げ + 箇条書きの記号(または番号)。
final RegExp _bulletPrefix = RegExp(
  r'^([ \t\u3000]*)(?:(・[ \u3000]?|[-*•][ \u3000])|(\d+)([.)])[ \u3000])',
);

TextEditingValue continueBullet(
  TextEditingValue oldValue,
  TextEditingValue newValue,
) {
  // 対象は「カーソル位置に改行が1つ入った」ときだけ。範囲選択の置き換えや
  // 貼り付け、かな漢字変換の途中には手を出さない。
  final oldSelection = oldValue.selection;
  final newSelection = newValue.selection;
  if (!oldSelection.isValid || !oldSelection.isCollapsed) return newValue;
  if (!newSelection.isValid || !newSelection.isCollapsed) return newValue;
  if (newValue.composing.isValid && !newValue.composing.isCollapsed) {
    return newValue;
  }
  final at = oldSelection.baseOffset;
  final oldText = oldValue.text;
  final newText = newValue.text;
  if (newText.length != oldText.length + 1) return newValue;
  if (newSelection.baseOffset != at + 1) return newValue;
  if (newText.codeUnitAt(at) != 0x0A) return newValue;
  if (newText.substring(0, at) != oldText.substring(0, at) ||
      newText.substring(at + 1) != oldText.substring(at)) {
    return newValue;
  }

  final lineStart = at == 0 ? 0 : oldText.lastIndexOf('\n', at - 1) + 1;
  final beforeCursor = oldText.substring(lineStart, at);
  final match = _bulletPrefix.firstMatch(beforeCursor);
  if (match == null) return newValue;
  final prefix = match.group(0)!;

  final nextBreak = oldText.indexOf('\n', at);
  final afterCursor = oldText.substring(
    at,
    nextBreak < 0 ? oldText.length : nextBreak,
  );
  if (beforeCursor.length == prefix.length && afterCursor.trim().isEmpty) {
    // 記号だけの行で改行した: 箇条書きを終える。
    final text = oldText.substring(0, lineStart) + oldText.substring(at);
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: lineStart),
    );
  }

  final indent = match.group(1)!;
  final number = match.group(3);
  final String nextPrefix;
  if (number == null) {
    nextPrefix = prefix;
  } else {
    final space = prefix.substring(prefix.length - 1);
    nextPrefix = '$indent${int.parse(number) + 1}${match.group(4)}$space';
  }
  final insertAt = at + 1;
  return TextEditingValue(
    text:
        newText.substring(0, insertAt) +
        nextPrefix +
        newText.substring(insertAt),
    selection: TextSelection.collapsed(offset: insertAt + nextPrefix.length),
  );
}

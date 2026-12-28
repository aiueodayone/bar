import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memo_app/utils/bullet_continuation.dart';
import 'package:memo_app/utils/memo_text.dart';

/// 「|」をカーソル位置として書いた文字列から入力欄の状態を作る。
TextEditingValue _value(String withCursor) {
  final at = withCursor.indexOf('|');
  return TextEditingValue(
    text: withCursor.replaceFirst('|', ''),
    selection: TextSelection.collapsed(offset: at),
  );
}

/// [before] のカーソル位置で改行キーを押したときの結果を「|」付きで返す。
String _pressEnter(String before) {
  final old = _value(before);
  final at = old.selection.baseOffset;
  final typed = TextEditingValue(
    text: '${old.text.substring(0, at)}\n${old.text.substring(at)}',
    selection: TextSelection.collapsed(offset: at + 1),
  );
  final result = continueBullet(old, typed);
  final cursor = result.selection.baseOffset;
  return '${result.text.substring(0, cursor)}|${result.text.substring(cursor)}';
}

void main() {
  group('splitMemoText / joinMemoText', () {
    test('the first line is the heading and the rest is the body', () {
      expect(splitMemoText('見出し\n本文1\n本文2'), ('見出し', '本文1\n本文2'));
      expect(splitMemoText('1行だけ'), ('1行だけ', ''));
      expect(splitMemoText('   \n\n'), ('', ''));
    });

    test('leading blank lines and trailing whitespace are dropped', () {
      expect(splitMemoText('\n\n見出し  \n本文\n\n'), ('見出し', '本文'));
    });

    test('a blank line after the heading survives a split/join round trip', () {
      const text = '見出し\n\n1段落目\n\n2段落目';
      final (title, content) = splitMemoText(text);
      expect(joinMemoText(title, content), text);
    });

    test('memos saved by older versions (separate title and body) open as '
        'one text and split back to the same parts', () {
      expect(joinMemoText('買い物', '牛乳\n卵'), '買い物\n牛乳\n卵');
      expect(splitMemoText(joinMemoText('買い物', '牛乳\n卵')), ('買い物', '牛乳\n卵'));
      expect(joinMemoText('', '本文だけ'), '本文だけ');
      expect(joinMemoText('見出しだけ', ''), '見出しだけ');
    });
  });

  group('bullet continuation', () {
    test(
      'Enter on a bullet line starts the next line with the same bullet',
      () {
        expect(_pressEnter('・りんご|'), '・りんご\n・|');
        expect(_pressEnter('- apple|'), '- apple\n- |');
        expect(_pressEnter('見出し\n  • 案A|'), '見出し\n  • 案A\n  • |');
      },
    );

    test('numbered lists count up', () {
      expect(_pressEnter('1. 最初|'), '1. 最初\n2. |');
      expect(_pressEnter('9) 九|'), '9) 九\n10) |');
    });

    test('Enter in the middle of a bullet line splits it into two bullets', () {
      expect(_pressEnter('・前半|後半'), '・前半\n・|後半');
    });

    test('Enter on an empty bullet removes it and ends the list', () {
      expect(_pressEnter('・りんご\n・|'), '・りんご\n|');
      expect(_pressEnter('1. a\n2. |'), '1. a\n|');
    });

    test('ordinary lines and hyphenated words are left alone', () {
      expect(_pressEnter('ふつうの行|'), 'ふつうの行\n|');
      expect(_pressEnter('-5度だった|'), '-5度だった\n|');
      expect(_pressEnter('|'), '\n|');
    });

    test(
      'nothing is inserted while Japanese input is still being composed',
      () {
        final old = _value('・へんかん|');
        final composing = TextEditingValue(
          text: '・へんかん\n',
          selection: const TextSelection.collapsed(offset: 6),
          composing: const TextRange(start: 1, end: 5),
        );
        expect(continueBullet(old, composing), composing);
      },
    );

    test('pasting or replacing a selection is not treated as Enter', () {
      final old = TextEditingValue(
        text: '・abc',
        selection: const TextSelection(baseOffset: 1, extentOffset: 4),
      );
      final replaced = _value('・\n|');
      expect(continueBullet(old, replaced), replaced);
    });
  });
}

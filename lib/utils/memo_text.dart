// メモの文章は入力欄1つで書き、その1行目を一覧の見出しとして使う。
// 保存するときは「見出し(1行目)」と「残り」に分けて持つ。

/// 見出しと残りを、入力欄に出す1つの文章につなぐ。
String joinMemoText(String title, String content) {
  if (title.isEmpty) return content;
  if (content.isEmpty) return title;
  return '$title\n$content';
}

/// 入力欄の文章を (見出し, 残り) に分ける。
///
/// 先頭の空行と末尾の空白は落とす。見出しのあとの空行は残す(分けてから
/// [joinMemoText] でつなぎ直しても、書いたとおりの行間に戻るように)。
(String title, String content) splitMemoText(String text) {
  final trimmed = text.trimLeft().trimRight();
  final lineEnd = trimmed.indexOf('\n');
  if (lineEnd < 0) return (trimmed, '');
  final title = trimmed.substring(0, lineEnd).trimRight();
  final content = trimmed.substring(lineEnd + 1);
  return (title, content.trim().isEmpty ? '' : content);
}

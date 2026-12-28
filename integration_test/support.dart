import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memo_app/data/genre_repository.dart';
import 'package:memo_app/data/memo_image_repository.dart';
import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/main.dart';
import 'package:memo_app/screens/memo_edit_screen.dart';
import 'package:memo_app/services/settings_service.dart';
import 'package:memo_app/widgets/memo_list_item.dart';

/// [finder] に一致するものが現れる(または [gone] なら消える)まで待つ。
///
/// 保存や削除はデータベースへの書き込みを待ってから画面が変わる。その間は
/// 画面の描き直しが予定されていないため、pumpAndSettle() だけだと書き込みが
/// 終わる前に「落ち着いた」と判断して先へ進んでしまうことがある(遅い
/// 仮想端末で実際にそれが原因で失敗した)。
///
/// [settle] を false にすると、見つかった時点ですぐ戻る。録音の再生中の
/// ように画面が動き続ける場面で使う(落ち着くのを待つと、短い録音は
/// 待っている間に再生が終わってしまう)。
Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  bool gone = false,
  bool settle = true,
}) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty == gone) break;
  }
  if (settle) await tester.pumpAndSettle();
}

/// [condition] が成り立つまで待つ。
Future<void> pumpUntilTrue(
  WidgetTester tester,
  bool Function() condition,
) async {
  for (var i = 0; i < 150; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (condition()) break;
  }
  await tester.pumpAndSettle();
}

/// アプリを最初から立ち上げ直す(毎回あたらしい画面の木を作る。同じ
/// `const MemoApp()` を渡すだけだと前のテストの状態が使い回される)。
///
/// `main()` は呼ばず [MemoApp] を直接出す。main() は広告SDKの初期化
/// (ネットワーク呼び出しを伴う)を裏で走らせるので、それをテストの
/// 不安定要因にしないため。広告は「解除済み」にして読み込ませない。
Future<void> pumpApp(WidgetTester tester) async {
  await SettingsService().setAdsRemoved(true);
  await tester.pumpWidget(
    KeyedSubtree(key: UniqueKey(), child: const MemoApp()),
  );
}

/// メモ・ジャンル・削除済みをすべて消す。
Future<void> clearAllData() async {
  final memos = MemoRepository();
  final images = MemoImageRepository();
  final genres = GenreRepository();
  for (final memo in [
    ...await memos.fetchMemos(),
    ...await memos.fetchTrashedMemos(),
  ]) {
    for (final image in await images.fetchImagesForMemo(memo.id)) {
      final file = File(image.path);
      if (await file.exists()) await file.delete();
    }
    await memos.deleteMemo(memo.id);
  }
  for (final genre in await genres.fetchGenres()) {
    await genres.deleteGenre(genre.id);
  }
}

/// データを空にしてアプリを立ち上げ、一覧画面が出るまで待つ。
Future<void> startClean(WidgetTester tester) async {
  await clearAllData();
  await SettingsService().setOnboardingSeen();
  await pumpApp(tester);
  await pumpUntil(tester, find.text('手もとメモ'));
  await pumpUntil(tester, find.byType(CircularProgressIndicator), gone: true);
}

Finder editorField() => find.descendant(
  of: find.byType(MemoEditScreen),
  matching: find.byType(TextField),
);

String editorText(WidgetTester tester) {
  return tester.widget<TextField>(editorField()).controller!.text;
}

/// いま一覧に並んでいるメモの見出しを、上から順に返す。
List<String> listedTitles(WidgetTester tester) {
  return tester
      .widgetList<MemoListItem>(find.byType(MemoListItem))
      .map((item) => item.memo.title)
      .toList();
}

/// 編集画面の「保存」を押し、一覧に戻るまで待つ。
Future<void> saveMemo(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, '保存'));
  await pumpUntil(tester, find.byType(MemoEditScreen), gone: true);
}

/// 一覧の「+」から新しいメモを書いて保存する。
Future<void> writeNewMemo(WidgetTester tester, String text) async {
  await tester.tap(find.byIcon(Icons.add));
  await pumpUntil(tester, editorField());
  await tester.enterText(editorField(), text);
  await saveMemo(tester);
  await pumpUntil(tester, find.text(text.split('\n').first));
}

/// 一覧で、見出しが [title] のメモを開く。
Future<void> openMemo(WidgetTester tester, String title) async {
  await tester.tap(find.text(title));
  await pumpUntil(tester, editorField());
}

/// 端末の「戻る」。
Future<void> pressBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pump(const Duration(milliseconds: 100));
}

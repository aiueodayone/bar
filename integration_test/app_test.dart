import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:memo_app/main.dart';
import 'package:memo_app/services/settings_service.dart';
import 'package:memo_app/widgets/memo_list_item.dart';

/// 実機/エミュレータ上で動かす結合テスト。CI では複数の Android API
/// レベルのエミュレータ上でこれを実行し、手もとに無い端末での動作を
/// 確認する(.github/workflows/build-apk.yml の integration_test ジョブ)。
///
/// ここでは `main()` を直接呼ばず [MemoApp] を pump する。main() は広告SDK
/// の初期化(ネットワーク呼び出しを伴う)を裏で走らせる作りになっており、
/// それをテストの不安定要因にしたくないため。広告はテスト開始前に
/// 「解除済み」にしておき、そもそも読み込ませない。
/// [finder] に一致するものが現れる(または [gone] なら消える)まで待つ。
///
/// 保存や削除はデータベースへの書き込みを待ってから画面が変わる。その間は
/// 画面の描き直しが予定されていないため、pumpAndSettle() だけだと書き込みが
/// 終わる前に「落ち着いた」と判断して先へ進んでしまうことがある(遅い
/// 仮想端末で実際にそれが原因で失敗した)。
Future<void> pumpUntil(
  WidgetTester tester,
  Finder finder, {
  bool gone = false,
}) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
    if (finder.evaluate().isEmpty == gone) break;
  }
  await tester.pumpAndSettle();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('起動 → オンボーディングのスキップ → テキストメモの作成・お気に入り登録・削除', (tester) async {
    await SettingsService().setAdsRemoved(true);

    await tester.pumpWidget(const MemoApp());
    // 起動時は設定の読み込みを待ってから最初の画面が決まる。
    await pumpUntil(tester, find.textContaining(RegExp('スキップ|手もとメモ')));

    // 初回起動はオンボーディングが挟まるので、スキップしてホームへ進む。
    final skipButton = find.text('スキップ');
    if (skipButton.evaluate().isNotEmpty) {
      await tester.tap(skipButton);
      await pumpUntil(tester, find.text('手もとメモ'));
    }

    expect(find.text('手もとメモ'), findsOneWidget);
    await pumpUntil(tester, find.textContaining('メモがありません'));
    expect(find.textContaining('メモがありません'), findsOneWidget);

    // 新規メモを作成する。
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();

    const title = '結合テストメモ';
    const content = 'Androidエミュレータ上で自動作成したメモです。';
    final textFields = find.byType(TextField);
    expect(textFields, findsNWidgets(2));
    await tester.enterText(textFields.first, title);
    await tester.enterText(textFields.at(1), content);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await pumpUntil(tester, find.byType(MemoListItem));

    // ホームに戻り、作成したメモが一覧に出ていることを確認する。
    expect(find.text(title), findsOneWidget);

    // お気に入りに登録する。
    final favoriteIcon = find.descendant(
      of: find.byType(MemoListItem),
      matching: find.byIcon(Icons.star_border_rounded),
    );
    expect(favoriteIcon, findsOneWidget);
    await tester.tap(favoriteIcon);
    final favoritedIcon = find.descendant(
      of: find.byType(MemoListItem),
      matching: find.byIcon(Icons.star_rounded),
    );
    await pumpUntil(tester, favoritedIcon);
    expect(favoritedIcon, findsOneWidget);

    // 検索欄で絞り込める(一致しない語では一覧から消え、消すと戻る)。
    final searchField = find.byType(TextField);
    await tester.enterText(searchField, 'どこにもない語');
    await pumpUntil(tester, find.byType(MemoListItem), gone: true);
    expect(find.byType(MemoListItem), findsNothing);
    await tester.enterText(searchField, '');
    await pumpUntil(tester, find.byType(MemoListItem));
    expect(find.byType(MemoListItem), findsOneWidget);

    // メモを開き、メニューから削除する。
    await tester.tap(find.byType(MemoListItem));
    await pumpUntil(tester, find.text(content));
    expect(find.text(content), findsOneWidget);

    await tester.tap(find.byTooltip('その他'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await pumpUntil(tester, find.textContaining('メモがありません'));

    expect(find.text(title), findsNothing);
    expect(find.textContaining('メモがありません'), findsOneWidget);
  });
}

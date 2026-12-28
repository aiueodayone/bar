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
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('起動 → オンボーディングのスキップ → テキストメモの作成・お気に入り登録・削除', (tester) async {
    await SettingsService().setAdsRemoved(true);

    await tester.pumpWidget(const MemoApp());
    await tester.pumpAndSettle();

    // 初回起動はオンボーディングが挟まるので、スキップしてホームへ進む。
    final skipButton = find.text('スキップ');
    if (skipButton.evaluate().isNotEmpty) {
      await tester.tap(skipButton);
      await tester.pumpAndSettle();
    }

    expect(find.text('手もとメモ'), findsOneWidget);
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
    await tester.pumpAndSettle();

    // ホームに戻り、作成したメモが一覧に出ていることを確認する。
    expect(find.text(title), findsOneWidget);

    // お気に入りに登録する。
    final favoriteIcon = find.descendant(
      of: find.byType(MemoListItem),
      matching: find.byIcon(Icons.star_border_rounded),
    );
    expect(favoriteIcon, findsOneWidget);
    await tester.tap(favoriteIcon);
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(MemoListItem),
        matching: find.byIcon(Icons.star_rounded),
      ),
      findsOneWidget,
    );

    // 検索欄で絞り込める(一致しない語では一覧から消え、消すと戻る)。
    final searchField = find.byType(TextField);
    // 検索は入力が止まってから少し待って実行されるので、その分を待つ。
    await tester.enterText(searchField, 'どこにもない語');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byType(MemoListItem), findsNothing);
    await tester.enterText(searchField, '');
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pumpAndSettle();
    expect(find.byType(MemoListItem), findsOneWidget);

    // メモを開き、メニューから削除する。
    await tester.tap(find.byType(MemoListItem));
    await tester.pumpAndSettle();
    expect(find.text(content), findsOneWidget);

    await tester.tap(find.byTooltip('その他'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('削除'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await tester.pumpAndSettle();

    expect(find.text(title), findsNothing);
    expect(find.textContaining('メモがありません'), findsOneWidget);
  });
}

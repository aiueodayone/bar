import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:memo_app/widgets/memo_list_item.dart';

import 'support.dart';

/// 録音 → 保存 → 再生の通しテスト。マイクの権限が要るので、CI では
/// このテストの前に adb でアプリへ権限を与えている
/// (.github/workflows/build-apk.yml)。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('録音して保存でき、再生・一時停止・続きから再生ができる', (tester) async {
    await startClean(tester);

    await tester.tap(find.byIcon(Icons.add));
    await pumpUntil(tester, editorField());
    await tester.enterText(editorField(), '録音のテスト');

    await tester.tap(find.text('録音'));
    await pumpUntil(tester, find.textContaining('録音中'));
    expect(
      find.textContaining('録音中'),
      findsOneWidget,
      reason: '録音が始まらない(マイクの権限が無い、または録音の開始に失敗)',
    );

    // 少し録ってから止める。
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(find.byIcon(Icons.stop));
    await pumpUntil(tester, find.byIcon(Icons.play_circle));
    expect(find.byIcon(Icons.play_circle), findsOneWidget);
    // 録音は1メモに1つなので、録音ボタンは消える。
    expect(find.text('録音'), findsNothing);

    await saveMemo(tester);
    await pumpUntil(tester, find.text('録音のテスト'));
    expect(
      find.descendant(
        of: find.byType(MemoListItem),
        matching: find.byIcon(Icons.mic_none),
      ),
      findsOneWidget,
    );

    // 開き直して再生 → 一時停止 → 続きから再生。
    await openMemo(tester, '録音のテスト');
    await pumpUntil(tester, find.byIcon(Icons.play_circle));
    await tester.tap(find.byIcon(Icons.play_circle));
    await pumpUntil(tester, find.byIcon(Icons.pause_circle));
    expect(find.byIcon(Icons.pause_circle), findsOneWidget);

    await tester.tap(find.byIcon(Icons.pause_circle));
    await pumpUntil(tester, find.byIcon(Icons.play_circle));
    await tester.tap(find.byIcon(Icons.play_circle));
    await pumpUntil(tester, find.byIcon(Icons.pause_circle));
    expect(find.byIcon(Icons.pause_circle), findsOneWidget);

    // 録音中のまま「戻る」をしても録音が保存されることも確かめる。
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
    await tester.tap(find.byIcon(Icons.add));
    await pumpUntil(tester, editorField());
    await tester.tap(find.text('録音'));
    await pumpUntil(tester, find.textContaining('録音中'));
    await tester.pump(const Duration(seconds: 1));
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
    await pumpUntil(tester, find.text('(無題のメモ)'));
    expect(listedTitles(tester).length, 2);

    await clearAllData();
  });
}

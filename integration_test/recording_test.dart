import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:memo_app/data/memo_repository.dart';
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
    await pumpUntil(tester, find.textContaining('録音中'), settle: false);
    expect(
      find.textContaining('録音中'),
      findsOneWidget,
      reason: '録音が始まらない(マイクの権限が無い、または録音の開始に失敗)',
    );

    // 一時停止と再開を試せるだけの長さを録ってから止める。
    await tester.pump(const Duration(seconds: 6));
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

    // 録音が実際にファイルとして残っていて、長さも記録されている。
    final saved = (await MemoRepository().fetchMemos()).single;
    final audioFile = File(saved.audioPath!);
    expect(await audioFile.exists(), isTrue);
    final audioBytes = await audioFile.length();
    final durationMs = saved.audioDurationMs ?? 0;
    // ignore: avoid_print
    print('recorded: $audioBytes bytes, $durationMs ms');
    // 16kHz・16bit・モノラルは1秒あたり約32KB。6秒録って1秒分も無ければ異常。
    expect(audioBytes, greaterThan(32000), reason: '録音ファイルの中身がほとんど無い');
    expect(durationMs, greaterThan(4000), reason: '録音の長さが記録されていない');

    // 開き直して再生 → 一時停止 → 続きから再生。
    await openMemo(tester, '録音のテスト');
    await pumpUntil(tester, find.byIcon(Icons.play_circle));
    await tester.tap(find.byIcon(Icons.play_circle));
    await pumpUntil(tester, find.byIcon(Icons.pause_circle), settle: false);
    expect(
      find.byIcon(Icons.pause_circle),
      findsOneWidget,
      reason: find.text('録音を再生できませんでした').evaluate().isNotEmpty
          ? '再生を始められなかった(アプリが「再生できませんでした」と表示)'
          : '再生中の表示にならない',
    );

    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byIcon(Icons.pause_circle));
    await pumpUntil(tester, find.byIcon(Icons.play_circle), settle: false);
    expect(find.byIcon(Icons.play_circle), findsOneWidget);

    await tester.tap(find.byIcon(Icons.play_circle));
    await pumpUntil(tester, find.byIcon(Icons.pause_circle), settle: false);
    expect(find.byIcon(Icons.pause_circle), findsOneWidget);

    // 最後まで再生し終わると、再生前の表示に戻る。
    await pumpUntil(tester, find.byIcon(Icons.play_circle), settle: false);
    expect(
      find.byIcon(Icons.play_circle),
      findsOneWidget,
      reason: '再生が終わっても表示が戻らない',
    );

    // 録音中のまま「戻る」をしても録音が保存されることも確かめる。
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
    await tester.tap(find.byIcon(Icons.add));
    await pumpUntil(tester, editorField());
    await tester.tap(find.text('録音'));
    await pumpUntil(tester, find.textContaining('録音中'), settle: false);
    await tester.pump(const Duration(seconds: 2));
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
    await pumpUntilTrue(tester, () => listedTitles(tester).length == 2);
    expect(listedTitles(tester).length, 2);
    final all = await MemoRepository().fetchMemos();
    expect(all.where((m) => m.audioPath != null).length, 2);

    await clearAllData();
  });
}

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'package:memo_app/data/memo_image_repository.dart';
import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/models/memo_image.dart';
import 'package:memo_app/services/backup_service.dart';
import 'package:memo_app/widgets/memo_list_item.dart';

import 'support.dart';

/// 実機/エミュレータ上で動かす通しテスト。CI では古い Android と新しい
/// Android の仮想端末でこれを実行し、手もとに無い端末での動作を確かめる
/// (.github/workflows/build-apk.yml の integration_test ジョブ)。
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('最初の案内を最後まで進めて、使い始められる', (tester) async {
    // このテストだけはデータを消さない(初回起動の状態で始めたいので、
    // ファイルの先頭に置いて最初に実行させる)。
    await pumpApp(tester);
    await pumpUntil(tester, find.textContaining(RegExp('次へ|手もとメモ')));

    if (find.text('次へ').evaluate().isNotEmpty) {
      expect(find.text('思いついたら、\nそのまま書く'), findsOneWidget);
      await tester.tap(find.text('次へ'));
      await pumpUntil(tester, find.text('あとから、\n1つにまとめる'));
      await tester.tap(find.text('次へ'));
      await pumpUntil(tester, find.text('はじめる'));
      await tester.tap(find.text('はじめる'));
    }
    await pumpUntil(tester, find.text('手もとメモ'));
    expect(find.text('手もとメモ'), findsOneWidget);
  });

  testWidgets('書いた1行目が見出しになり、開いて戻るだけでは並びが変わらず、検索で探せる', (tester) async {
    await startClean(tester);
    expect(find.textContaining('まだメモがありません'), findsOneWidget);

    await writeNewMemo(tester, 'りんごの案\n・赤い\n・甘い');
    await writeNewMemo(tester, 'みかんの案');
    expect(listedTitles(tester), ['みかんの案', 'りんごの案']);
    // 1行目が見出し、残りがその下に出る。
    expect(find.textContaining('・赤い'), findsOneWidget);

    // 開いて、何も変えずに「戻る」。並び(=更新日時)は変わらない。
    await openMemo(tester, 'りんごの案');
    expect(editorText(tester), 'りんごの案\n・赤い\n・甘い');
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
    expect(listedTitles(tester), ['みかんの案', 'りんごの案']);

    // 書き足して保存すると、いちばん上に来る。
    await openMemo(tester, 'りんごの案');
    await tester.enterText(editorField(), 'りんごの案\n・赤い\n・甘い\n・丸い');
    await saveMemo(tester);
    expect(listedTitles(tester), ['りんごの案', 'みかんの案']);

    // 検索(ひらがなで打ってもカタカナの語に一致する)。
    await tester.enterText(find.byType(TextField), 'みかん');
    await pumpUntil(tester, find.text('りんごの案'), gone: true);
    expect(listedTitles(tester), ['みかんの案']);
    await tester.enterText(find.byType(TextField), 'どこにもない語');
    await pumpUntil(tester, find.byType(MemoListItem), gone: true);
    expect(find.textContaining('に一致するメモがありません'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '');
    await pumpUntil(tester, find.text('りんごの案'));
    expect(listedTitles(tester).length, 2);
  });

  testWidgets('箇条書きの行で改行すると、次の行にも記号が入る', (tester) async {
    await startClean(tester);
    await tester.tap(find.byIcon(Icons.add));
    await pumpUntil(tester, editorField());

    await tester.enterText(editorField(), '・ひとつめ');
    await tester.enterText(editorField(), '・ひとつめ\n');
    await tester.pump();
    expect(editorText(tester), '・ひとつめ\n・');

    await tester.enterText(editorField(), '1. 番号つき');
    await tester.enterText(editorField(), '1. 番号つき\n');
    await tester.pump();
    expect(editorText(tester), '1. 番号つき\n2. ');
    await saveMemo(tester);
  });

  testWidgets('ジャンルを作ってメモを分類し、ジャンルで絞り込める', (tester) async {
    await startClean(tester);
    await writeNewMemo(tester, '分類しないメモ');

    await tester.tap(find.byIcon(Icons.add));
    await pumpUntil(tester, editorField());
    await tester.enterText(editorField(), '分類するメモ');
    await tester.tap(find.text('未分類'));
    await pumpUntil(tester, find.text('新しいジャンルを作成'));
    await tester.tap(find.text('新しいジャンルを作成'));
    await pumpUntil(tester, find.byType(AlertDialog));
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'テスト用',
    );
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, '保存'),
      ),
    );
    await pumpUntil(tester, find.byType(AlertDialog), gone: true);
    // 作ったジャンルが、そのままこのメモのジャンルとして選ばれている。
    await pumpUntil(tester, find.text('テスト用'));
    await saveMemo(tester);

    // 一覧上部のジャンルで絞り込む。
    await tester.tap(find.text('テスト用').first);
    await pumpUntil(tester, find.text('分類しないメモ'), gone: true);
    expect(listedTitles(tester), ['分類するメモ']);
    await tester.tap(find.text('未分類'));
    await pumpUntil(tester, find.text('分類するメモ'), gone: true);
    expect(listedTitles(tester), ['分類しないメモ']);
    await tester.tap(find.text('すべて'));
    await pumpUntil(tester, find.text('分類するメモ'));
    expect(listedTitles(tester).length, 2);
  });

  testWidgets('お気に入りにすると先頭に来て、お気に入りだけに絞り込める', (tester) async {
    await startClean(tester);
    await writeNewMemo(tester, '古いけれど大事');
    await writeNewMemo(tester, '新しいメモ');
    expect(listedTitles(tester), ['新しいメモ', '古いけれど大事']);

    final star = find.descendant(
      of: find.widgetWithText(MemoListItem, '古いけれど大事'),
      matching: find.byTooltip('お気に入りに登録'),
    );
    await tester.tap(star);
    await pumpUntil(tester, find.byTooltip('お気に入りを解除'));
    expect(listedTitles(tester), ['古いけれど大事', '新しいメモ']);

    await tester.tap(find.byTooltip('絞り込み'));
    await pumpUntil(tester, find.text('お気に入りだけ表示'));
    await tester.tap(find.text('お気に入りだけ表示'));
    await pumpUntil(tester, find.text('新しいメモ'), gone: true);
    await pressBack(tester); // シートを閉じる
    await pumpUntil(tester, find.text('お気に入りだけ表示'), gone: true);
    expect(listedTitles(tester), ['古いけれど大事']);

    // 効いている絞り込みはタグで出ていて、タップで外せる。
    await tester.tap(find.text('お気に入り'));
    await pumpUntil(tester, find.text('新しいメモ'));
    expect(listedTitles(tester).length, 2);
  });

  testWidgets('長押しで選んだ2つのメモを、1つにまとめられる', (tester) async {
    await startClean(tester);
    await writeNewMemo(tester, '断片その1\n最初に思いついたこと');
    await writeNewMemo(tester, '断片その2');

    await tester.longPress(find.text('断片その1'));
    await pumpUntil(tester, find.text('1件選択中'));
    await tester.tap(find.text('断片その2'));
    await pumpUntil(tester, find.text('2件選択中'));

    await tester.tap(find.text('まとめる'));
    await pumpUntil(tester, find.byType(AlertDialog));
    await tester.tap(find.widgetWithText(FilledButton, 'まとめる'));
    await pumpUntil(tester, find.text('断片その2'), gone: true);

    expect(listedTitles(tester), ['断片その1']);
    await openMemo(tester, '断片その1');
    expect(editorText(tester), '断片その1\n最初に思いついたこと\n\n断片その2');
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
  });

  testWidgets('削除したメモは「削除済み」から元に戻せる。中身を全部消したメモも同じ場所に入る', (tester) async {
    await startClean(tester);
    await writeNewMemo(tester, 'メニューから消すメモ');
    await writeNewMemo(tester, '中身を消すメモ');

    await openMemo(tester, 'メニューから消すメモ');
    await tester.tap(find.byTooltip('その他'));
    await pumpUntil(tester, find.text('削除'));
    await tester.tap(find.text('削除'));
    await pumpUntil(tester, find.byType(AlertDialog));
    await tester.tap(find.widgetWithText(TextButton, '削除'));
    await pumpUntil(tester, find.text('メニューから消すメモ'), gone: true);

    await openMemo(tester, '中身を消すメモ');
    await tester.enterText(editorField(), '');
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await pumpUntil(tester, find.textContaining('まだメモがありません'));

    await tester.tap(find.byTooltip('設定'));
    await pumpUntil(tester, find.text('削除済みのメモ'));
    await tester.tap(find.text('削除済みのメモ'));
    await pumpUntil(tester, find.text('メニューから消すメモ'));
    // 消す前の中身のまま入っている。
    expect(find.text('中身を消すメモ'), findsOneWidget);

    final restoreButtons = find.widgetWithText(TextButton, '元に戻す');
    expect(restoreButtons, findsNWidgets(2));
    await tester.tap(restoreButtons.first);
    await pumpUntilTrue(tester, () => restoreButtons.evaluate().length == 1);
    await tester.tap(restoreButtons);
    await pumpUntil(tester, find.text('削除済みのメモはありません'));

    await pressBack(tester);
    await pumpUntil(tester, find.text('設定'));
    await pressBack(tester);
    await pumpUntil(tester, find.text('手もとメモ'));
    await pumpUntil(tester, find.text('中身を消すメモ'));
    expect(listedTitles(tester).toSet(), {'メニューから消すメモ', '中身を消すメモ'});
  });

  testWidgets('ダークモードに切り替えられ、元にも戻せる', (tester) async {
    await startClean(tester);
    await writeNewMemo(tester, '表示の確認');

    Brightness brightness() =>
        Theme.of(tester.element(find.byType(Scaffold).first)).brightness;

    await tester.tap(find.byTooltip('設定'));
    await pumpUntil(tester, find.text('ダークモード'));
    expect(brightness(), Brightness.light);
    await tester.tap(find.text('ダークモード'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.dark);

    await tester.tap(find.text('ダークモード'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    await pressBack(tester);
    await pumpUntil(tester, find.text('表示の確認'));
  });

  testWidgets('バックアップを作り、メモと添付を消してから復元すると、文章も添付ファイルも元に戻る', (tester) async {
    await clearAllData();
    final memos = MemoRepository();
    final images = MemoImageRepository();
    final documents = await getApplicationDocumentsDirectory();

    // 実際のアプリと同じ場所に、録音と写真のファイルを置く。
    final audioDir = await Directory(p.join(documents.path, 'voice_memos'))
        .create(recursive: true);
    final imageDir = await Directory(p.join(documents.path, 'memo_images'))
        .create(recursive: true);
    final audioFile = File(p.join(audioDir.path, 'voice_backup_test.wav'));
    final imageFile = File(p.join(imageDir.path, 'picked_backup_test.jpg'));
    final audioBytes = List<int>.generate(4000, (i) => i % 251);
    final imageBytes = List<int>.generate(3000, (i) => (i * 7) % 256);
    await audioFile.writeAsBytes(audioBytes);
    await imageFile.writeAsBytes(imageBytes);

    final now = DateTime.now();
    await memos.upsertMemo(
      Memo(
        id: 'backup-memo',
        title: 'バックアップするメモ',
        content: '本文\n2行目',
        audioPath: audioFile.path,
        audioDurationMs: 1234,
        createdAt: now,
        updatedAt: now,
        isFavorite: true,
      ),
    );
    await images.insertImage(
      MemoImage(
        id: 'backup-image',
        memoId: 'backup-memo',
        path: imageFile.path,
        sortOrder: 0,
        createdAt: now,
      ),
    );

    final service = BackupService();
    final (bytes, fileName) = await service.createBackupBytes();
    expect(fileName, endsWith('.zip'));
    expect(bytes.length, greaterThan(audioBytes.length + imageBytes.length));

    // メモを消し、添付ファイルも端末から無くした状態にする。
    await clearAllData();
    for (final file in [audioFile, imageFile]) {
      if (await file.exists()) await file.delete();
    }
    expect(await memos.fetchMemos(), isEmpty);
    expect(await audioFile.exists(), isFalse);
    expect(await imageFile.exists(), isFalse);

    final (memoCount, _) = await service.restoreFromBackup(bytes);
    expect(memoCount, 1);

    final restored = (await memos.fetchMemos()).single;
    expect(restored.title, 'バックアップするメモ');
    expect(restored.content, '本文\n2行目');
    expect(restored.isFavorite, isTrue);
    expect(restored.audioDurationMs, 1234);
    expect(await File(restored.audioPath!).readAsBytes(), audioBytes);
    final restoredImage = (await images.fetchImagesForMemo('backup-memo'))
        .single;
    expect(await File(restoredImage.path).readAsBytes(), imageBytes);

    // 復元したメモが、アプリの一覧にもそのまま出る。
    await pumpApp(tester);
    await pumpUntil(tester, find.text('バックアップするメモ'));
    expect(
      find.descendant(
        of: find.byType(MemoListItem),
        matching: find.byIcon(Icons.image_outlined),
      ),
      findsWidgets,
    );
    await clearAllData();
  });
}

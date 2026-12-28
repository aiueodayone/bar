import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:memo_app/models/genre.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/providers/app_settings_provider.dart';
import 'package:memo_app/providers/genre_provider.dart';
import 'package:memo_app/providers/memo_provider.dart';
import 'package:memo_app/screens/memo_edit_screen.dart';

import 'support/fake_repositories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemoryMemoRepository memos;
  late InMemoryMemoImageRepository images;
  late InMemoryGenreRepository genres;

  final longAgo = DateTime(2026, 1, 1, 9);

  setUpAll(stubAudioPluginChannels);

  setUp(() {
    SharedPreferences.setMockInitialValues({'ads_removed': true});
    memos = InMemoryMemoRepository();
    images = InMemoryMemoImageRepository();
    genres = InMemoryGenreRepository([
      Genre(id: 'work', name: '仕事', color: Colors.blue),
    ]);
  });

  Memo existing({
    String title = '買い物',
    String content = '牛乳\n卵',
    bool favorite = false,
  }) {
    final memo = Memo(
      id: 'm1',
      title: title,
      content: content,
      createdAt: longAgo,
      updatedAt: longAgo,
      isFavorite: favorite,
    );
    memos.seed(memo);
    return memo;
  }

  /// 「一覧」役の画面を出し、そこからメモ編集画面を開く。
  Future<void> openEditor(WidgetTester tester, {String? memoId}) async {
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => MemoProvider(repository: memos)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) => GenreProvider(repository: genres)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) =>
                AppSettingsProvider(purchaseService: NoStorePurchaseService())
                  ..init(),
          ),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MemoEditScreen(
                        memoId: memoId,
                        repository: memos,
                        imageRepository: images,
                      ),
                    ),
                  ),
                  child: const Text('一覧の画面'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('一覧の画面'));
    await tester.pumpAndSettle();
  }

  String fieldText(WidgetTester tester) {
    return tester.widget<TextField>(find.byType(TextField)).controller!.text;
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, '保存'));
    await tester.pumpAndSettle();
  }

  Future<void> pressBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  }

  Finder editorIsOpen() => find.byType(MemoEditScreen);
  Finder listIsShowing() => find.text('一覧の画面').hitTestable();

  group('new memo', () {
    testWidgets('the first line becomes the heading and the rest the body', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), 'アプリの案\n・検索を速く\n・色を減らす');
      await tapSave(tester);

      expect(editorIsOpen(), findsNothing);
      final saved = memos.rows.values.single;
      expect(saved.title, 'アプリの案');
      expect(saved.content, '・検索を速く\n・色を減らす');
    });

    testWidgets('a single line is saved as a heading with no body', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '牛乳を買う');
      await tapSave(tester);

      expect(memos.rows.values.single.title, '牛乳を買う');
      expect(memos.rows.values.single.content, '');
    });

    testWidgets('saving with nothing written just closes and creates nothing', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '   \n\n ');
      await tapSave(tester);

      expect(editorIsOpen(), findsNothing);
      expect(memos.rows, isEmpty);
    });

    testWidgets('the system back button saves too', (tester) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '戻るで保存');
      await pressBack(tester);

      expect(editorIsOpen(), findsNothing);
      expect(memos.rows.values.single.title, '戻るで保存');
    });

    testWidgets('tapping save twice in a row saves once and closes only the '
        'editor, not the screen underneath', (tester) async {
      // 1回目の保存がまだ終わっていないうちに、2回目のタップが届く状況。
      memos.writeDelay = const Duration(milliseconds: 200);
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '二度押し');
      final save = find.widgetWithText(FilledButton, '保存');
      await tester.tap(save);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(listIsShowing(), findsOneWidget);
      expect(memos.upsertCount, 1);
    });

    testWidgets('Enter on a bullet line continues the list in the real field', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '・りんご');
      await tester.enterText(find.byType(TextField), '・りんご\n');
      expect(fieldText(tester), '・りんご\n・');

      // 記号だけの行でもう一度改行すると、箇条書きが終わる。
      await tester.enterText(find.byType(TextField), '・りんご\n・\n');
      expect(fieldText(tester), '・りんご\n');
    });

    testWidgets('a genre chosen in the picker is saved with the memo', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '会議のメモ');
      await tester.tap(find.text('未分類'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仕事'));
      await tester.pumpAndSettle();
      await tapSave(tester);

      expect(memos.rows.values.single.genreId, 'work');
    });

    testWidgets('a genre created from the picker is selected for this memo, '
        'and closing the dialog raises no error', (tester) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField), '新ジャンルのメモ');
      await tester.tap(find.text('未分類'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('新しいジャンルを作成'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      // 名前が空のまま保存しようとすると、理由を表示して閉じない。
      await tester.tap(find.descendant(of: dialog, matching: find.text('保存')));
      await tester.pumpAndSettle();
      expect(find.text('ジャンル名を入力してください'), findsOneWidget);

      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        'アイデア',
      );
      await tester.tap(find.descendant(of: dialog, matching: find.text('保存')));
      // 閉じるアニメーションの途中の描画も含めて確かめる。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(dialog, findsNothing);
      expect(find.text('アイデア'), findsOneWidget);

      await tapSave(tester);
      final created = genres.genres.singleWhere((g) => g.name == 'アイデア');
      expect(memos.rows.values.single.genreId, created.id);
    });

    testWidgets('the menu offers share but not delete', (tester) async {
      await openEditor(tester);
      await tester.tap(find.byTooltip('その他'));
      await tester.pumpAndSettle();

      expect(find.text('共有'), findsOneWidget);
      expect(find.text('削除'), findsNothing);
    });
  });

  group('existing memo', () {
    testWidgets('heading and body open as one text', (tester) async {
      existing();
      await openEditor(tester, memoId: 'm1');

      expect(fieldText(tester), '買い物\n牛乳\n卵');
    });

    testWidgets('opening and going back without changes saves nothing, so '
        'the date and the position in the list stay as they were', (
      tester,
    ) async {
      existing();
      await openEditor(tester, memoId: 'm1');
      await pressBack(tester);

      expect(editorIsOpen(), findsNothing);
      expect(memos.upsertCount, 0);
      expect(memos.rows['m1']!.updatedAt, longAgo);
    });

    testWidgets('a memo from an older version (no heading, text only in the '
        'body) is not rewritten just by opening it', (tester) async {
      existing(title: '', content: '一行目\n二行目');
      await openEditor(tester, memoId: 'm1');
      expect(fieldText(tester), '一行目\n二行目');
      await tapSave(tester);

      expect(memos.upsertCount, 0);
      expect(memos.rows['m1']!.title, '');
      expect(memos.rows['m1']!.content, '一行目\n二行目');
    });

    testWidgets('editing the text saves it and moves the date forward', (
      tester,
    ) async {
      existing();
      await openEditor(tester, memoId: 'm1');
      await tester.enterText(find.byType(TextField), '買い物\n牛乳\n卵\nパン');
      await tapSave(tester);

      expect(memos.upsertCount, 1);
      expect(memos.rows['m1']!.content, '牛乳\n卵\nパン');
      expect(memos.rows['m1']!.updatedAt.isAfter(longAgo), isTrue);
    });

    testWidgets('changing only the star updates the star without touching '
        'the date', (tester) async {
      existing();
      await openEditor(tester, memoId: 'm1');
      await tester.tap(find.byTooltip('お気に入りに登録'));
      await tester.pump();
      await tapSave(tester);

      expect(memos.rows['m1']!.isFavorite, isTrue);
      expect(memos.upsertCount, 0);
      expect(memos.setFavoriteCount, 1);
      expect(memos.rows['m1']!.updatedAt, longAgo);
    });

    testWidgets('erasing all the text moves the memo to the trash with its '
        'previous text intact, instead of silently keeping it', (tester) async {
      existing();
      await openEditor(tester, memoId: 'm1');
      await tester.enterText(find.byType(TextField), '');
      await tapSave(tester);

      expect(editorIsOpen(), findsNothing);
      expect(memos.rows['m1']!.isDeleted, isTrue);
      expect(memos.rows['m1']!.title, '買い物');
      expect(memos.rows['m1']!.content, '牛乳\n卵');
      expect(find.textContaining('削除済み'), findsOneWidget);
    });

    testWidgets('delete from the menu asks first, then moves it to the trash', (
      tester,
    ) async {
      existing();
      await openEditor(tester, memoId: 'm1');
      await tester.tap(find.byTooltip('その他'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除'));
      await tester.pumpAndSettle();

      // キャンセルすれば何も起きない。
      await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
      await tester.pumpAndSettle();
      expect(editorIsOpen(), findsOneWidget);
      expect(memos.rows['m1']!.isDeleted, isFalse);

      await tester.tap(find.byTooltip('その他'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '削除'));
      await tester.pumpAndSettle();

      expect(editorIsOpen(), findsNothing);
      expect(memos.rows['m1']!.isDeleted, isTrue);
    });

    testWidgets('a memo that no longer exists closes straight away with a '
        'message instead of an editor nobody can leave', (tester) async {
      await openEditor(tester, memoId: 'gone');

      expect(editorIsOpen(), findsNothing);
      expect(listIsShowing(), findsOneWidget);
      expect(find.text('このメモは見つかりませんでした'), findsOneWidget);
    });

    testWidgets('a memo whose genre has since been deleted can still be '
        'saved (as unclassified)', (tester) async {
      memos.seed(
        Memo(
          id: 'm1',
          title: '古いジャンル',
          content: '',
          genreId: 'deleted-genre',
          createdAt: longAgo,
          updatedAt: longAgo,
        ),
      );
      await openEditor(tester, memoId: 'm1');
      expect(find.text('未分類'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '古いジャンル\n追記');
      await tapSave(tester);

      expect(editorIsOpen(), findsNothing);
      expect(memos.rows['m1']!.genreId, isNull);
      expect(memos.rows['m1']!.content, '追記');
    });
  });
}

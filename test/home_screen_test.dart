import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/models/genre.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/providers/app_settings_provider.dart';
import 'package:memo_app/providers/genre_provider.dart';
import 'package:memo_app/providers/memo_provider.dart';
import 'package:memo_app/screens/home_screen.dart';
import 'package:memo_app/widgets/memo_list_item.dart';

import 'support/fake_repositories.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late InMemoryMemoRepository memos;
  late MemoProvider memoProvider;

  setUpAll(stubAudioPluginChannels);

  setUp(() {
    SharedPreferences.setMockInitialValues({'ads_removed': true});
    memos = InMemoryMemoRepository();
  });

  void seed(
    String id,
    String title, {
    String content = '',
    int hour = 9,
    String? genreId,
    bool favorite = false,
    bool audio = false,
    bool image = false,
  }) {
    final at = DateTime(2026, 1, 1, hour);
    memos.seed(
      Memo(
        id: id,
        title: title,
        content: content,
        createdAt: at,
        updatedAt: at,
        genreId: genreId,
        isFavorite: favorite,
        audioPath: audio ? '/tmp/$id.wav' : null,
        hasImage: image,
      ),
    );
  }

  Future<void> pumpHome(WidgetTester tester) async {
    memoProvider = MemoProvider(repository: memos);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: memoProvider..load()),
          ChangeNotifierProvider(
            create: (_) => GenreProvider(
              repository: InMemoryGenreRepository([
                Genre(id: 'work', name: '仕事', color: Colors.blue),
              ]),
            )..load(),
          ),
          ChangeNotifierProvider(
            create: (_) =>
                AppSettingsProvider(purchaseService: NoStorePurchaseService())
                  ..init(),
          ),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 検索は入力が止まってから少し待って実行される。
  Future<void> search(WidgetTester tester, String query) async {
    await tester.enterText(find.byType(TextField), query);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  }

  List<String> listedTitles(WidgetTester tester) {
    return tester
        .widgetList<MemoListItem>(find.byType(MemoListItem))
        .map((item) => item.memo.title)
        .toList();
  }

  testWidgets('with no memos it says so and how to start', (tester) async {
    await pumpHome(tester);

    expect(find.text('まだメモがありません'), findsOneWidget);
    expect(find.byType(MemoListItem), findsNothing);
  });

  testWidgets('favourites come first, then newest first', (tester) async {
    seed('a', '古い', hour: 8);
    seed('b', '新しい', hour: 10);
    seed('c', 'お気に入り', hour: 7, favorite: true);
    await pumpHome(tester);

    expect(listedTitles(tester), ['お気に入り', '新しい', '古い']);
  });

  group('search', () {
    testWidgets('narrows the list, ignoring hiragana/katakana differences', (
      tester,
    ) async {
      seed('a', 'メモアプリの案');
      seed('b', '買い物');
      await pumpHome(tester);

      await search(tester, 'めも');
      expect(listedTitles(tester), ['メモアプリの案']);
    });

    testWidgets('no match shows the searched word, and clearing brings the '
        'list back', (tester) async {
      seed('a', '買い物');
      await pumpHome(tester);

      await search(tester, 'zzz');
      expect(find.text('「zzz」に一致するメモがありません'), findsOneWidget);

      await tester.tap(find.byTooltip('検索をクリア'));
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(listedTitles(tester), ['買い物']);
      expect(memoProvider.searchQuery, '');
    });

    testWidgets('the back button clears a search instead of leaving the app', (
      tester,
    ) async {
      seed('a', '買い物');
      seed('b', '会議');
      await pumpHome(tester);
      await search(tester, '会議');
      expect(listedTitles(tester), ['会議']);

      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(listedTitles(tester).toSet(), {'買い物', '会議'});
    });
  });

  group('filters', () {
    testWidgets('a genre chip shows only that genre; 未分類 shows the rest', (
      tester,
    ) async {
      seed('a', '仕事のメモ', genreId: 'work');
      seed('b', 'その他');
      await pumpHome(tester);

      await tester.tap(find.text('仕事').first);
      await tester.pumpAndSettle();
      expect(listedTitles(tester), ['仕事のメモ']);

      await tester.tap(find.text('未分類'));
      await tester.pumpAndSettle();
      expect(listedTitles(tester), ['その他']);

      await tester.tap(find.text('すべて'));
      await tester.pumpAndSettle();
      expect(listedTitles(tester).length, 2);
    });

    testWidgets('the filter sheet narrows by favourites and attachments, '
        'shows what is active as tags, and a tag tap removes it', (
      tester,
    ) async {
      seed('a', '星つき', favorite: true);
      seed('b', '録音つき', audio: true);
      seed('c', '写真つき', image: true);
      seed('d', 'なにもなし');
      await pumpHome(tester);

      await tester.tap(find.byTooltip('絞り込み'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('お気に入りだけ表示'));
      await tester.pumpAndSettle();
      expect(memoProvider.favoritesOnly, isTrue);

      // シートを閉じると、効いている条件がタグで見えている。
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(listedTitles(tester), ['星つき']);
      expect(find.text('お気に入り'), findsOneWidget);

      await tester.tap(find.text('お気に入り'));
      await tester.pumpAndSettle();
      expect(memoProvider.favoritesOnly, isFalse);
      expect(listedTitles(tester).length, 4);

      // 添付は複数選ぶと「どれか1つでも付いている」メモになる。
      await tester.tap(find.byTooltip('絞り込み'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, '音声'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilterChip, '写真'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(listedTitles(tester).toSet(), {'録音つき', '写真つき'});
    });

    testWidgets('when filters hide everything, one tap clears them', (
      tester,
    ) async {
      seed('a', 'ふつうのメモ');
      await pumpHome(tester);
      memoProvider.setFavoritesOnly(true);
      await tester.pumpAndSettle();
      expect(find.text('条件に合うメモがありません'), findsOneWidget);

      await tester.tap(find.text('絞り込みを解除'));
      await tester.pumpAndSettle();
      expect(listedTitles(tester), ['ふつうのメモ']);
    });
  });

  group('selection', () {
    testWidgets('long press selects; まとめる appears only with two or more; '
        'the back button leaves selection mode', (tester) async {
      seed('a', 'ひとつめ', hour: 8);
      seed('b', 'ふたつめ', hour: 9);
      await pumpHome(tester);

      await tester.longPress(find.text('ひとつめ'));
      await tester.pumpAndSettle();
      expect(find.text('1件選択中'), findsOneWidget);
      expect(find.text('まとめる'), findsNothing);

      // 選択中はタップで選択が増える(メモは開かない)。
      await tester.tap(find.text('ふたつめ'));
      await tester.pumpAndSettle();
      expect(find.text('2件選択中'), findsOneWidget);
      expect(find.text('まとめる'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('手もとメモ'), findsOneWidget);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    Future<void> selectBoth(WidgetTester tester) async {
      await tester.longPress(find.text('ひとつめ'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('ふたつめ'));
      await tester.pumpAndSettle();
    }

    testWidgets('merging asks first; confirming merges the selected memos '
        'and leaves selection mode', (tester) async {
      seed('a', 'ひとつめ', hour: 8);
      seed('b', 'ふたつめ', hour: 9);
      await pumpHome(tester);
      await selectBoth(tester);

      await tester.tap(find.text('まとめる'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, 'キャンセル'));
      await tester.pumpAndSettle();
      expect(memos.mergeCalls, isEmpty);
      expect(find.text('2件選択中'), findsOneWidget);

      await tester.tap(find.text('まとめる'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'まとめる'));
      await tester.pumpAndSettle();

      expect(memos.mergeCalls.single.toSet(), {'a', 'b'});
      expect(find.text('手もとメモ'), findsOneWidget);
      expect(find.text('1つのメモにまとめました'), findsOneWidget);
    });

    testWidgets('when two selected memos have recordings, it explains why '
        'and keeps the selection so one can be deselected', (tester) async {
      seed('a', 'ひとつめ', hour: 8, audio: true);
      seed('b', 'ふたつめ', hour: 9, audio: true);
      memos.mergeResult = MemoMergeResult.multipleRecordings;
      await pumpHome(tester);
      await selectBoth(tester);

      await tester.tap(find.text('まとめる'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'まとめる'));
      await tester.pumpAndSettle();

      expect(find.textContaining('録音のあるメモは1件まで'), findsOneWidget);
      expect(find.text('2件選択中'), findsOneWidget);
    });

    testWidgets('deleting the selection moves those memos to the trash', (
      tester,
    ) async {
      seed('a', 'ひとつめ', hour: 8);
      seed('b', 'ふたつめ', hour: 9);
      seed('c', 'のこす', hour: 10);
      await pumpHome(tester);
      await selectBoth(tester);

      await tester.tap(find.byTooltip('削除'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '削除'));
      await tester.pumpAndSettle();

      expect(listedTitles(tester), ['のこす']);
      expect(memos.rows['a']!.isDeleted, isTrue);
      expect(memos.rows['b']!.isDeleted, isTrue);
    });
  });

  testWidgets('tapping the star toggles the favourite without leaving the '
      'list or showing a loading spinner', (tester) async {
    seed('a', 'メモ');
    await pumpHome(tester);

    await tester.tap(find.byTooltip('お気に入りに登録'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.pumpAndSettle();

    expect(memos.rows['a']!.isFavorite, isTrue);
    expect(find.byTooltip('お気に入りを解除'), findsOneWidget);
  });
}

// 主要画面を実際のフォント・サンプルデータで描画して PNG に書き出す。
// 見た目を変えたときに、実機なしで前後を見比べるための道具。
// ファイル名が *_test.dart ではないので通常の `flutter test` では走らない。
//
//   SHOT_DIR=/絶対パス flutter test test/screenshots/render_screens.dart --update-goldens
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:memo_app/data/genre_repository.dart';
import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/models/genre.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/providers/app_lock_provider.dart';
import 'package:memo_app/providers/app_settings_provider.dart';
import 'package:memo_app/providers/genre_provider.dart';
import 'package:memo_app/providers/memo_provider.dart';
import 'package:memo_app/screens/home_screen.dart';
import 'package:memo_app/screens/memo_edit_screen.dart';
import 'package:memo_app/screens/settings_screen.dart';
import 'package:memo_app/services/purchase_service.dart';
import 'package:memo_app/theme/app_theme_data.dart';
import 'package:memo_app/utils/kana.dart';
import 'package:memo_app/screens/app_lock_screen.dart';
import 'package:memo_app/screens/genre_management_screen.dart';
import 'package:memo_app/screens/onboarding_screen.dart';
import 'package:memo_app/screens/privacy_info_screen.dart';
import 'package:memo_app/screens/theme_selection_screen.dart';
import 'package:memo_app/screens/trash_screen.dart';
import 'package:memo_app/widgets/memo_list_item.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

final _genres = [
  Genre(id: 'work', name: '仕事', color: Colors.blue),
  Genre(id: 'life', name: '生活', color: Colors.teal),
  Genre(id: 'idea', name: 'アイデア', color: Colors.orange),
];

List<Memo> _sampleMemos() {
  final now = DateTime.now();
  Memo memo(
    String id,
    String title,
    String content,
    Duration ago, {
    String? genreId,
    bool audio = false,
    bool image = false,
    bool video = false,
    bool favorite = false,
  }) {
    final at = now.subtract(ago);
    return Memo(
      id: id,
      title: title,
      content: content,
      genreId: genreId,
      audioPath: audio ? '/tmp/$id.wav' : null,
      createdAt: at,
      updatedAt: at,
      isFavorite: favorite,
      hasImage: image,
      hasVideo: video,
    );
  }

  return [
    memo(
      '1',
      '来週の打ち合わせ',
      '資料は金曜までに共有。会議室は3階、参加は5名の予定',
      const Duration(minutes: 20),
      genreId: 'work',
      audio: true,
      favorite: true,
    ),
    memo(
      '2',
      '買い物リスト',
      '牛乳、卵、食パン、洗剤、電池(単3)',
      const Duration(hours: 3),
      genreId: 'life',
    ),
    memo(
      '3',
      'ホワイトボードの写真',
      '',
      const Duration(days: 1, hours: 2),
      genreId: 'work',
      image: true,
    ),
    memo(
      '4',
      '',
      'アプリのアイコン、もう少し線を太くしたい。色は今のままでよさそう',
      const Duration(days: 2),
      genreId: 'idea',
    ),
    memo(
      '5',
      '引っ越しの見積もり',
      '2社に連絡済み。現地確認の動画あり',
      const Duration(days: 5),
      genreId: 'life',
      audio: true,
      image: true,
      video: true,
    ),
    memo('6', '読みたい本', '', const Duration(days: 12)),
    memo(
      '7',
      '歯医者の予約',
      '次回は来月の第2火曜、午後',
      const Duration(days: 40),
      genreId: 'life',
    ),
  ];
}

class _FakeMemoRepository extends MemoRepository {
  @override
  Future<List<Memo>> fetchMemos({
    String? genreId,
    String searchQuery = '',
    bool favoritesOnly = false,
    Set<MemoAttachmentFilter> attachmentFilters = const {},
  }) async {
    final query = normalizeForSearch(searchQuery.trim());
    final memos =
        _sampleMemos()
            .where(
              (m) =>
                  query.isEmpty ||
                  normalizeForSearch(m.title).contains(query) ||
                  normalizeForSearch(m.content).contains(query),
            )
            .toList()
          ..sort((a, b) {
            if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
            return b.updatedAt.compareTo(a.updatedAt);
          });
    return memos;
  }

  @override
  Future<List<Memo>> fetchTrashedMemos() async {
    final now = DateTime.now();
    return [
      for (final (i, memo) in _sampleMemos().take(3).indexed)
        memo.copyWith(
          deletedAt: now.subtract(Duration(days: i, hours: 2 + i * 7)),
        ),
    ];
  }
}

class _FakePurchaseService extends PurchaseService {
  @override
  Future<void> initialize() async {}
}

class _FakeGenreRepository extends GenreRepository {
  @override
  Future<List<Genre>> fetchGenres() async => _genres;
}

Future<void> _loadFonts() async {
  final noto = FontLoader('NotoSansJP')
    ..addFont(
      File('assets/fonts/NotoSansJP-Variable.ttf')
          .readAsBytes()
          .then((b) => ByteData.sublistView(b)),
    );
  await noto.load();

  final flutterRoot = Platform.environment['FLUTTER_ROOT']!;
  final icons = FontLoader('MaterialIcons')
    ..addFont(
      File(
        '$flutterRoot/bin/cache/artifacts/material_fonts/'
        'MaterialIcons-Regular.otf',
      ).readAsBytes().then((b) => ByteData.sublistView(b)),
    );
  await icons.load();
}

String _out(String name) {
  final dir = Platform.environment['SHOT_DIR'] ?? 'out';
  return '$dir/$name.png';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFonts();
    // 録音・再生のプラグインは実機にしか無い。描画するだけなので、
    // それらのチャンネルへの呼び出しは「成功(null)」で受け流す。
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.allMessagesHandler = (channel, handler, message) async {
      if (channel.startsWith('xyz.luan/audioplayers') ||
          channel.startsWith('com.llfbandit.record')) {
        return const StandardMethodCodec().encodeSuccessEnvelope(null);
      }
      return handler?.call(message);
    };
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({'ads_removed': true});
  });

  Future<void> pumpScreen(
    WidgetTester tester,
    Widget screen, {
    bool dark = false,
  }) async {
    // 実機(タッチ操作)と同じ見た目にする。既定のままだとキーボード操作用の
    // フォーカス枠がボタンに描かれる。
    FocusManager.instance.highlightStrategy =
        FocusHighlightStrategy.alwaysTouch;
    // テストでは影が黒い枠線に置き換えられる。実機と同じ柔らかい影で描く。
    // (テストの終了時に元へ戻さないと検査で失敗するので、撮影のたびに
    // [shot] の中で戻している。)
    debugDisableShadows = false;
    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    if (dark) {
      SharedPreferences.setMockInitialValues({
        'ads_removed': true,
        'dark_mode_enabled': true,
      });
    }

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) =>
                MemoProvider(repository: _FakeMemoRepository())..load(),
          ),
          ChangeNotifierProvider(
            create: (_) =>
                GenreProvider(repository: _FakeGenreRepository())..load(),
          ),
          ChangeNotifierProvider(
            create: (_) =>
                AppSettingsProvider(purchaseService: _FakePurchaseService())
                  ..init(),
          ),
          ChangeNotifierProvider(create: (_) => AppLockProvider()..init()),
        ],
        child: Builder(
          builder: (context) {
            final settings = context.watch<AppSettingsProvider>();
            return MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ja', 'JP'),
              supportedLocales: const [Locale('ja', 'JP')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              themeMode: settings.darkModeEnabled
                  ? ThemeMode.dark
                  : ThemeMode.light,
              theme: buildAppTheme(
                settings.currentTheme.seedColor,
                Brightness.light,
              ),
              darkTheme: buildAppTheme(
                settings.currentTheme.seedColor,
                Brightness.dark,
              ),
              home: screen,
            );
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> shot(String name) async {
    try {
      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile(_out(name)),
      );
    } finally {
      debugDisableShadows = true;
    }
  }

  testWidgets('home', (tester) async {
    await pumpScreen(tester, const HomeScreen());
    await shot('home');
  });

  testWidgets('home dark', (tester) async {
    await pumpScreen(tester, const HomeScreen(), dark: true);
    await shot('home_dark');
  });

  testWidgets('edit', (tester) async {
    await pumpScreen(tester, const MemoEditScreen());
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '来週の打ち合わせ');
    await tester.enterText(
      fields.at(1),
      '資料は金曜までに共有。\n会議室は3階、参加は5名の予定。\n\n'
      '・議題1: スケジュールの確認\n・議題2: 担当の割り振り',
    );
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    await shot('edit');
  });

  testWidgets('settings', (tester) async {
    await pumpScreen(tester, const SettingsScreen());
    await shot('settings');
    debugDisableShadows = false;
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot('settings_2');
  });

  testWidgets('home search', (tester) async {
    await pumpScreen(tester, const HomeScreen());
    await tester.enterText(find.byType(TextField), '会議');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await shot('home_search');
    debugDisableShadows = false;
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await shot('home_search_empty');
  });

  testWidgets('home filter sheet', (tester) async {
    await pumpScreen(tester, const HomeScreen());
    await tester.tap(find.byIcon(Icons.tune));
    await tester.pumpAndSettle();
    await tester.tap(find.text('音声'));
    await tester.pumpAndSettle();
    await shot('home_filter_sheet');
  });

  testWidgets('home selection', (tester) async {
    await pumpScreen(tester, const HomeScreen());
    await tester.longPress(find.byType(MemoListItem).at(1));
    await tester.pumpAndSettle();
    await shot('home_selection');
  });

  testWidgets('edit genre sheet', (tester) async {
    await pumpScreen(tester, const MemoEditScreen());
    await tester.tap(find.text('未分類'));
    await tester.pumpAndSettle();
    await shot('edit_genre_sheet');
  });

  testWidgets('edit menu', (tester) async {
    await pumpScreen(tester, const MemoEditScreen());
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    await shot('edit_menu');
  });

  testWidgets('others', (tester) async {
    await pumpScreen(tester, const TrashScreen());
    await shot('trash');
    await pumpScreen(tester, const GenreManagementScreen());
    await shot('genres');
    await pumpScreen(tester, const ThemeSelectionScreen());
    await shot('themes');
    await pumpScreen(tester, const PrivacyInfoScreen());
    await shot('privacy');
    await pumpScreen(tester, const AppLockScreen());
    await shot('lock');
    await pumpScreen(tester, const OnboardingScreen());
    await shot('onboarding');
  });
}

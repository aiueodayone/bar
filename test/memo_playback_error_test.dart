import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:memo_app/models/memo.dart';
import 'package:memo_app/providers/app_settings_provider.dart';
import 'package:memo_app/providers/genre_provider.dart';
import 'package:memo_app/providers/memo_provider.dart';
import 'package:memo_app/screens/memo_edit_screen.dart';

import 'support/fake_repositories.dart';

// このテストだけ別ファイルにしている。再生プラグインはアプリ全体で1度だけ
// 行う初期化を持っていて、同じファイルの別のテストで先に初期化が始まって
// いると、テストの仕組み上その続きが進まず、再生の呼び出しが返ってこない。
// ファイルを分ければ、このテストの中で初期化から行われる。
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(stubAudioPluginChannels);

  testWidgets('when the recording cannot be played, the editor says so '
      'instead of doing nothing', (tester) async {
    SharedPreferences.setMockInitialValues({'ads_removed': true});
    addTearDown(() => audioPluginsFail = false);
    final at = DateTime(2026, 1, 1, 9);
    final memos = InMemoryMemoRepository()
      ..seed(
        Memo(
          id: 'm1',
          title: '録音つき',
          content: '',
          createdAt: at,
          updatedAt: at,
          audioPath: '/nonexistent/voice.wav',
          audioDurationMs: 3000,
        ),
      );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider(
            create: (_) => MemoProvider(repository: memos)..load(),
          ),
          ChangeNotifierProvider(
            create: (_) =>
                GenreProvider(repository: InMemoryGenreRepository([]))..load(),
          ),
          ChangeNotifierProvider(
            create: (_) =>
                AppSettingsProvider(purchaseService: NoStorePurchaseService())
                  ..init(),
          ),
        ],
        child: MaterialApp(
          home: MemoEditScreen(
            memoId: 'm1',
            repository: memos,
            imageRepository: InMemoryMemoImageRepository(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    audioPluginsFail = true;
    await tester.tap(find.byIcon(Icons.play_circle));
    await tester.pumpAndSettle();
    audioPluginsFail = false;

    expect(tester.takeException(), isNull);
    expect(find.text('録音を再生できませんでした'), findsOneWidget);
    // 再生中の表示にはならない。
    expect(find.byIcon(Icons.play_circle), findsOneWidget);
    expect(find.byIcon(Icons.pause_circle), findsNothing);
  });
}

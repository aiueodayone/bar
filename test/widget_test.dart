import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memo_app/models/genre.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/widgets/memo_list_item.dart';

void main() {
  testWidgets('MemoListItem shows title and genre name', (tester) async {
    final now = DateTime(2026, 1, 1, 9, 30);
    final memo = Memo(
      id: 'm1',
      title: '買い物リスト',
      content: '牛乳、卵、パン',
      createdAt: now,
      updatedAt: now,
      genreId: 'g1',
    );
    final genre = Genre(id: 'g1', name: '生活', color: Colors.teal);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemoListItem(
            memo: memo,
            genre: genre,
            onTap: () {},
            onLongPress: () {},
          ),
        ),
      ),
    );

    expect(find.text('買い物リスト'), findsOneWidget);
    expect(find.text('生活'), findsOneWidget);
  });

  Future<void> pumpItem(WidgetTester tester, Memo memo, {String query = ''}) {
    return tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MemoListItem(
            memo: memo,
            genre: null,
            searchQuery: query,
            onTap: () {},
            onLongPress: () {},
          ),
        ),
      ),
    );
  }

  final now = DateTime(2026, 1, 1, 9, 30);

  testWidgets('MemoListItem: a text-only memo shows the notes icon and no '
      'attachment icons', (tester) async {
    await pumpItem(
      tester,
      Memo(id: 'm', title: 'プレーン', content: '', createdAt: now, updatedAt: now),
    );

    expect(find.byIcon(Icons.notes), findsOneWidget);
    expect(find.byIcon(Icons.mic_none), findsNothing);
    expect(find.byIcon(Icons.image_outlined), findsNothing);
    expect(find.byIcon(Icons.videocam_outlined), findsNothing);
  });

  testWidgets('MemoListItem: with one attachment type, only the leading icon '
      'shows it (no duplicate in the meta line)', (tester) async {
    await pumpItem(
      tester,
      Memo(
        id: 'm',
        title: '写真のみ',
        content: '',
        createdAt: now,
        updatedAt: now,
        hasImage: true,
      ),
    );

    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    expect(find.byIcon(Icons.notes), findsNothing);
  });

  testWidgets('MemoListItem: with audio+photo+video, the leading icon shows '
      'the top-priority type and the meta line lists all three', (
    tester,
  ) async {
    await pumpItem(
      tester,
      Memo(
        id: 'm',
        title: '全部入り',
        content: '',
        audioPath: '/tmp/audio.m4a',
        createdAt: now,
        updatedAt: now,
        hasImage: true,
        hasVideo: true,
      ),
    );

    // 動画は左端のアイコン(最優先)と内訳の両方に出るので2つ。
    expect(find.byIcon(Icons.videocam_outlined), findsNWidgets(2));
    expect(find.byIcon(Icons.image_outlined), findsOneWidget);
    expect(find.byIcon(Icons.mic_none), findsOneWidget);
  });

  testWidgets('MemoListItem: when the search term matches deep inside the '
      'content, the preview is cut around the match instead of the start', (
    tester,
  ) async {
    await pumpItem(
      tester,
      Memo(
        id: 'm',
        title: '旅行の計画',
        content: '最初は関係のない話が長く続きます。そのあとで持ち物にパスポートを忘れないことと書いてあります。',
        createdAt: now,
        updatedAt: now,
      ),
      query: 'ぱすぽーと',
    );

    final preview = tester
        .widgetList<RichText>(find.byType(RichText))
        .map((w) => w.text.toPlainText())
        .firstWhere((text) => text.contains('パスポート'));
    expect(preview, startsWith('…'));
    expect(preview.indexOf('パスポート'), lessThan(12));
  });

  testWidgets('MemoListItem: a search term next to an emoji does not break '
      'the preview text', (tester) async {
    await pumpItem(
      tester,
      Memo(
        id: 'm',
        title: '絵文字',
        content: '😀😀😀😀😀😀😀😀😀😀😀😀めも',
        createdAt: now,
        updatedAt: now,
      ),
      query: 'メモ',
    );

    expect(tester.takeException(), isNull);
  });
}

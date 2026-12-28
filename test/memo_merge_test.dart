import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:memo_app/data/database_helper.dart';
import 'package:memo_app/data/genre_repository.dart';
import 'package:memo_app/data/memo_image_repository.dart';
import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/models/genre.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/models/memo_image.dart';
import 'package:flutter/material.dart' show Colors;

import 'support/db_test_utils.dart';

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final dbHelper = DatabaseHelper.forTesting('test_memo_merge.db');
  final memos = MemoRepository(dbHelper: dbHelper);
  final images = MemoImageRepository(dbHelper: dbHelper);
  final genres = GenreRepository(dbHelper: dbHelper);

  setUp(() => clearMemoDatabase(dbHelper));

  Memo memo(
    String id, {
    String title = '',
    String content = '',
    int minute = 0,
    String? audioPath,
    String? genreId,
    bool favorite = false,
  }) {
    final at = DateTime(2026, 1, 1, 9, minute);
    return Memo(
      id: id,
      title: title,
      content: content,
      createdAt: at,
      updatedAt: at,
      audioPath: audioPath,
      audioDurationMs: audioPath == null ? null : 1000,
      genreId: genreId,
      isFavorite: favorite,
    );
  }

  Future<void> addImage(
    String id,
    String memoId,
    int order, {
    bool video = false,
  }) {
    return images.insertImage(
      MemoImage(
        id: id,
        memoId: memoId,
        path: '/tmp/$id',
        sortOrder: order,
        createdAt: DateTime(2026),
        type: video ? MemoAttachmentType.video : MemoAttachmentType.image,
      ),
    );
  }

  test('texts are joined oldest first with a blank line between, into the '
      'oldest memo; the others are gone', () async {
    await memos.upsertMemo(memo('c', title: '三つ目', minute: 3));
    await memos.upsertMemo(memo('a', title: '最初の案', content: '詳しく', minute: 1));
    await memos.upsertMemo(memo('b', content: '二つ目は本文だけ', minute: 2));

    // 選んだ順ではなく、書いた順でつながる。
    final result = await memos.mergeMemos(['c', 'a', 'b']);

    expect(result, MemoMergeResult.merged);
    final all = await memos.fetchMemos();
    expect(all.map((m) => m.id), ['a']);
    expect(all.single.title, '最初の案');
    expect(all.single.content, '詳しく\n\n二つ目は本文だけ\n\n三つ目');
    expect(all.single.createdAt, DateTime(2026, 1, 1, 9, 1));
    expect(all.single.updatedAt.isAfter(DateTime(2026, 1, 1, 9, 3)), isTrue);
    expect(await memos.fetchTrashedMemos(), isEmpty);
  });

  test('photos and videos of every memo end up on the merged memo, in memo '
      'order then original order', () async {
    await memos.upsertMemo(memo('a', title: 'A', minute: 1));
    await memos.upsertMemo(memo('b', title: 'B', minute: 2));
    await addImage('a-1', 'a', 0);
    await addImage('b-2', 'b', 1, video: true);
    await addImage('b-1', 'b', 0);

    await memos.mergeMemos(['a', 'b']);

    final merged = await images.fetchImagesForMemo('a');
    expect(merged.map((i) => i.id), ['a-1', 'b-1', 'b-2']);
    expect(merged.last.isVideo, isTrue);
    expect(await images.fetchImagesForMemo('b'), isEmpty);
    final listed = (await memos.fetchMemos()).single;
    expect(listed.hasImage, isTrue);
    expect(listed.hasVideo, isTrue);
  });

  test(
    'the one recording, the first genre and a favourite mark carry over',
    () async {
      await genres.upsertGenre(Genre(id: 'g', name: '仕事', color: Colors.blue));
      await memos.upsertMemo(memo('a', title: 'A', minute: 1));
      await memos.upsertMemo(
        memo(
          'b',
          title: 'B',
          minute: 2,
          audioPath: '/tmp/b.wav',
          genreId: 'g',
          favorite: true,
        ),
      );

      await memos.mergeMemos(['a', 'b']);

      final merged = (await memos.fetchMemos()).single;
      expect(merged.id, 'a');
      expect(merged.audioPath, '/tmp/b.wav');
      expect(merged.audioDurationMs, 1000);
      expect(merged.genreId, 'g');
      expect(merged.isFavorite, isTrue);
    },
  );

  test('two memos with recordings are refused and nothing changes', () async {
    await memos.upsertMemo(
      memo('a', title: 'A', minute: 1, audioPath: '/tmp/a.wav'),
    );
    await memos.upsertMemo(
      memo('b', title: 'B', minute: 2, audioPath: '/tmp/b.wav'),
    );
    await addImage('b-1', 'b', 0);

    final result = await memos.mergeMemos(['a', 'b']);

    expect(result, MemoMergeResult.multipleRecordings);
    final all = await memos.fetchMemos();
    expect(all.map((m) => m.id).toSet(), {'a', 'b'});
    expect((await images.fetchImagesForMemo('b')).map((i) => i.id), ['b-1']);
  });

  test('fewer than two existing memos (one id, a duplicate, a trashed or '
      'unknown memo) is not a merge', () async {
    await memos.upsertMemo(memo('a', title: 'A', minute: 1));
    await memos.upsertMemo(memo('trashed', title: 'T', minute: 2));
    await memos.softDeleteMemos(['trashed']);

    expect(await memos.mergeMemos(['a']), MemoMergeResult.tooFewMemos);
    expect(await memos.mergeMemos(['a', 'a']), MemoMergeResult.tooFewMemos);
    expect(
      await memos.mergeMemos(['a', 'trashed']),
      MemoMergeResult.tooFewMemos,
    );
    expect(await memos.mergeMemos(['a', 'nope']), MemoMergeResult.tooFewMemos);

    expect((await memos.fetchMemos()).single.title, 'A');
    expect((await memos.fetchTrashedMemos()).single.id, 'trashed');
  });

  test('empty memos (attachment only) add no blank paragraphs', () async {
    await memos.upsertMemo(memo('a', minute: 1));
    await memos.upsertMemo(memo('b', title: '文章あり', minute: 2));
    await addImage('a-1', 'a', 0);

    await memos.mergeMemos(['a', 'b']);

    final merged = (await memos.fetchMemos()).single;
    expect(merged.title, '文章あり');
    expect(merged.content, '');
  });
}

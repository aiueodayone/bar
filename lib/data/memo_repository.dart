import 'package:sqflite/sqflite.dart';

import '../models/memo.dart';
import '../utils/kana.dart';
import '../utils/memo_text.dart';
import 'database_helper.dart';

/// [MemoRepository.mergeMemos] の結果。
enum MemoMergeResult {
  merged,

  /// まとめる対象が2件に満たない(既に削除されていた等)。
  tooFewMemos,

  /// 録音のあるメモが2件以上含まれている。
  multipleRecordings,
}

/// メモの永続化(検索・ジャンル絞り込みを含む)を担うリポジトリ。
class MemoRepository {
  MemoRepository({DatabaseHelper? dbHelper})
    : _dbHelper = dbHelper ?? DatabaseHelper.instance;

  final DatabaseHelper _dbHelper;

  /// ごみ箱に入っている(deleted_at が非NULLの)メモは含まない。
  /// お気に入りは常に一覧の先頭にまとまる(updated_at DESC は
  /// お気に入り内・お気に入りでない中それぞれでの並び順)。
  Future<List<Memo>> fetchMemos({
    String? genreId,
    String searchQuery = '',
    bool favoritesOnly = false,
    Set<MemoAttachmentFilter> attachmentFilters = const {},
  }) async {
    final db = await _dbHelper.database;
    final where = <String>['deleted_at IS NULL'];
    final args = <Object?>[];

    if (genreId == 'unassigned') {
      where.add('genre_id IS NULL');
    } else if (genreId != null) {
      where.add('genre_id = ?');
      args.add(genreId);
    }
    if (favoritesOnly) {
      where.add('is_favorite = 1');
    }

    final rows = await db.query(
      'memos',
      where: where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'is_favorite DESC, updated_at DESC',
    );
    var memos = rows.map(Memo.fromMap).toList();

    // ひらがな・カタカナを区別せず検索できるよう、SQLの LIKE ではなく
    // 正規化した文字列同士を Dart 側で比較する(メモ数はSQLiteに任せる
    // 規模ではないので、性能上の問題にはならない)。
    final trimmed = searchQuery.trim();
    if (trimmed.isNotEmpty) {
      final normalizedQuery = normalizeForSearch(trimmed);
      memos = memos.where((memo) {
        return normalizeForSearch(memo.title).contains(normalizedQuery) ||
            normalizeForSearch(memo.content).contains(normalizedQuery);
      }).toList();
    }

    memos = await _withAttachmentFlags(db, memos);

    // 添付種別フィルタ(音声/写真/動画、複数選択でOR条件)。hasImage/
    // hasVideo は _withAttachmentFlags が埋めた後でないと判定できないため、
    // ここで最後に絞り込む。
    if (attachmentFilters.isNotEmpty) {
      memos = memos.where((memo) {
        return (attachmentFilters.contains(MemoAttachmentFilter.audio) &&
                memo.hasAudio) ||
            (attachmentFilters.contains(MemoAttachmentFilter.image) &&
                memo.hasImage) ||
            (attachmentFilters.contains(MemoAttachmentFilter.video) &&
                memo.hasVideo);
      }).toList();
    }

    return memos;
  }

  /// 一覧画面(MemoListItem)で添付の種類(写真・動画)をアイコンで示す
  /// ための情報を、1回のクエリでまとめて取得して付与する。1件ずつ
  /// memo_images を問い合わせる(N+1)のを避けるため。
  ///
  /// メモのIDを `IN (?, ?, …)` で並べて絞り込むことはしない。SQLite には
  /// 1つのSQL文に渡せる値の数に上限があり(Android 11 以前に入っている
  /// SQLite では999個)、メモが1000件を超えた時点でこのクエリが失敗して
  /// 一覧が一切表示できなくなるため。添付の表は全体を読んでも小さい。
  Future<List<Memo>> _withAttachmentFlags(Database db, List<Memo> memos) async {
    if (memos.isEmpty) return memos;

    final rows = await db.rawQuery(
      'SELECT DISTINCT memo_id, type FROM memo_images',
    );

    final imageMemoIds = <String>{};
    final videoMemoIds = <String>{};
    for (final row in rows) {
      final memoId = row['memo_id']! as String;
      if (row['type'] == 'video') {
        videoMemoIds.add(memoId);
      } else {
        imageMemoIds.add(memoId);
      }
    }

    if (imageMemoIds.isEmpty && videoMemoIds.isEmpty) return memos;

    return [
      for (final memo in memos)
        memo.copyWith(
          hasImage: imageMemoIds.contains(memo.id),
          hasVideo: videoMemoIds.contains(memo.id),
        ),
    ];
  }

  /// ごみ箱に入っているメモを、削除日時が新しい順に返す。
  Future<List<Memo>> fetchTrashedMemos() async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'memos',
      where: 'deleted_at IS NOT NULL',
      orderBy: 'deleted_at DESC',
    );
    return rows.map(Memo.fromMap).toList();
  }

  /// [cutoff] より前にごみ箱入りしたメモ(保存期限切れ)を返す。
  Future<List<Memo>> fetchExpiredTrash(DateTime cutoff) async {
    final db = await _dbHelper.database;
    final rows = await db.query(
      'memos',
      where: 'deleted_at IS NOT NULL AND deleted_at < ?',
      whereArgs: [cutoff.millisecondsSinceEpoch],
    );
    return rows.map(Memo.fromMap).toList();
  }

  Future<Memo?> fetchMemoById(String id) async {
    final db = await _dbHelper.database;
    final rows = await db.query('memos', where: 'id = ?', whereArgs: [id]);
    if (rows.isEmpty) return null;
    return Memo.fromMap(rows.first);
  }

  Future<void> upsertMemo(Memo memo) async {
    final db = await _dbHelper.database;
    // ConflictAlgorithm.replace は使わない。既存行との主キー衝突時、
    // SQLite は「UPDATE」ではなく実際には「既存行を DELETE してから
    // INSERT」で処理するため、memo_images の
    // "FOREIGN KEY (memo_id) REFERENCES memos (id) ON DELETE CASCADE"
    // が発火し、そのメモに添付した画像・動画の行が保存のたびに毎回
    // 消えてしまう(実機で「写真・動画を追加すると前のものが消える/
    // 上書きされる」という報告の実際の原因だった)。既存行があれば
    // UPDATE、なければ INSERT にすることで、行を削除せずに更新し、
    // カスケード削除を発火させない。
    final updated = await db.update(
      'memos',
      memo.toMap(),
      where: 'id = ?',
      whereArgs: [memo.id],
    );
    if (updated == 0) {
      await db.insert('memos', memo.toMap());
    }
  }

  /// お気に入りの ON/OFF だけを更新する(他の列には触れない)。
  Future<void> setFavorite(String id, bool isFavorite) async {
    final db = await _dbHelper.database;
    await db.update(
      'memos',
      {'is_favorite': isFavorite ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// ごみ箱に移動する(deleted_at をセットするだけで、行は残す)。
  Future<void> softDeleteMemos(List<String> ids) async {
    if (ids.isEmpty) return;
    final db = await _dbHelper.database;
    final deletedAt = DateTime.now().millisecondsSinceEpoch;
    // 1つのSQL文に渡せる値の数には上限がある(古い SQLite では999個)ので、
    // 大量に選択された場合に備えて分割して実行する。
    const chunkSize = 500;
    await db.transaction((txn) async {
      for (var start = 0; start < ids.length; start += chunkSize) {
        final end = start + chunkSize > ids.length
            ? ids.length
            : start + chunkSize;
        final chunk = ids.sublist(start, end);
        final placeholders = List.filled(chunk.length, '?').join(',');
        await txn.update(
          'memos',
          {'deleted_at': deletedAt},
          where: 'id IN ($placeholders)',
          whereArgs: chunk,
        );
      }
    });
  }

  /// 複数のメモを1つにまとめる。
  ///
  /// いちばん古いメモを土台にして、作成した順に文章をつなげる。写真・動画は
  /// すべて土台のメモに付け替え、録音・ジャンル・お気に入りも引き継ぐ。
  /// まとめられた側のメモは(内容はすべて土台に移っているので)行ごと消す。
  /// 途中で失敗した場合は何も変わらない(1つのトランザクションで行う)。
  ///
  /// 録音は1メモに1つしか持てないので、録音のあるメモが2件以上含まれる
  /// 場合はまとめない(どれかの録音を黙って捨てることになるため)。
  Future<MemoMergeResult> mergeMemos(List<String> ids) async {
    final db = await _dbHelper.database;
    return db.transaction((txn) async {
      final memos = <Memo>[];
      for (final id in ids.toSet()) {
        final rows = await txn.query(
          'memos',
          where: 'id = ? AND deleted_at IS NULL',
          whereArgs: [id],
        );
        if (rows.isNotEmpty) memos.add(Memo.fromMap(rows.first));
      }
      if (memos.length < 2) return MemoMergeResult.tooFewMemos;

      memos.sort((a, b) {
        final byCreated = a.createdAt.compareTo(b.createdAt);
        return byCreated != 0 ? byCreated : a.id.compareTo(b.id);
      });
      final withAudio = memos.where((m) => m.hasAudio).toList();
      if (withAudio.length > 1) return MemoMergeResult.multipleRecordings;

      final target = memos.first;
      final others = memos.skip(1).toList();

      final text = memos
          .map((m) => joinMemoText(m.title, m.content.trimRight()))
          .where((t) => t.trim().isNotEmpty)
          .join('\n\n');
      final (title, content) = splitMemoText(text);

      String? genreId;
      for (final memo in memos) {
        if (memo.genreId != null) {
          genreId = memo.genreId;
          break;
        }
      }
      final audio = withAudio.isEmpty ? null : withAudio.first;

      // 写真・動画を土台のメモの末尾に、メモの順・元の並び順のまま付け替える。
      final maxOrder = await txn.rawQuery(
        'SELECT MAX(sort_order) AS m FROM memo_images WHERE memo_id = ?',
        [target.id],
      );
      var nextOrder = ((maxOrder.first['m'] as int?) ?? -1) + 1;
      for (final other in others) {
        final images = await txn.query(
          'memo_images',
          columns: ['id'],
          where: 'memo_id = ?',
          whereArgs: [other.id],
          orderBy: 'sort_order ASC',
        );
        for (final image in images) {
          await txn.update(
            'memo_images',
            {'memo_id': target.id, 'sort_order': nextOrder++},
            where: 'id = ?',
            whereArgs: [image['id']],
          );
        }
      }

      await txn.update(
        'memos',
        {
          'title': title,
          'content': content,
          'genre_id': genreId,
          'audio_path': audio?.audioPath,
          'audio_duration_ms': audio?.audioDurationMs,
          'is_favorite': memos.any((m) => m.isFavorite) ? 1 : 0,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [target.id],
      );

      // 付け替えを終えてから消す(先に消すと ON DELETE CASCADE で写真・動画の
      // 行まで消えてしまう)。
      for (final other in others) {
        await txn.delete('memos', where: 'id = ?', whereArgs: [other.id]);
      }
      return MemoMergeResult.merged;
    });
  }

  /// ごみ箱から元に戻す(deleted_at を NULL に戻す)。
  Future<void> restoreMemo(String id) async {
    final db = await _dbHelper.database;
    await db.update(
      'memos',
      {'deleted_at': null},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 行そのものを完全に削除する。ごみ箱からの完全削除・保存期限切れの
  /// 自動削除の両方で使う。
  Future<void> deleteMemo(String id) async {
    final db = await _dbHelper.database;
    await db.delete('memos', where: 'id = ?', whereArgs: [id]);
  }

  /// ごみ箱に入っているものは数えない。
  Future<int> countByGenre(String genreId) async {
    final db = await _dbHelper.database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM memos WHERE genre_id = ? AND deleted_at IS NULL',
      [genreId],
    );
    return Sqflite.firstIntValue(result) ?? 0;
  }
}

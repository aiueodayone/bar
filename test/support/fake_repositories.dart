import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:memo_app/data/genre_repository.dart';
import 'package:memo_app/data/memo_image_repository.dart';
import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/models/genre.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/models/memo_image.dart';
import 'package:memo_app/services/purchase_service.dart';
import 'package:memo_app/utils/kana.dart';

/// メモを端末のデータベースではなくメモリ上に持つ。画面のテスト用。
class InMemoryMemoRepository extends MemoRepository {
  final Map<String, Memo> rows = {};
  int upsertCount = 0;
  int setFavoriteCount = 0;

  /// 書き込みにかかる時間。実機ではデータベースへの保存に少し時間がかかり、
  /// その間に次の操作が届くことがある。その状況を再現したいテストで設定する。
  Duration? writeDelay;

  void seed(Memo memo) => rows[memo.id] = memo;

  /// [mergeMemos] が返す結果(テストごとに差し替える)。
  MemoMergeResult mergeResult = MemoMergeResult.merged;
  final List<List<String>> mergeCalls = [];

  @override
  Future<List<Memo>> fetchMemos({
    String? genreId,
    String searchQuery = '',
    bool favoritesOnly = false,
    Set<MemoAttachmentFilter> attachmentFilters = const {},
  }) async {
    final query = normalizeForSearch(searchQuery.trim());
    bool matches(Memo m) {
      if (m.isDeleted) return false;
      if (genreId == 'unassigned' && m.genreId != null) return false;
      if (genreId != null && genreId != 'unassigned' && m.genreId != genreId) {
        return false;
      }
      if (favoritesOnly && !m.isFavorite) return false;
      if (query.isNotEmpty &&
          !normalizeForSearch(m.title).contains(query) &&
          !normalizeForSearch(m.content).contains(query)) {
        return false;
      }
      if (attachmentFilters.isNotEmpty &&
          !((attachmentFilters.contains(MemoAttachmentFilter.audio) &&
                  m.hasAudio) ||
              (attachmentFilters.contains(MemoAttachmentFilter.image) &&
                  m.hasImage) ||
              (attachmentFilters.contains(MemoAttachmentFilter.video) &&
                  m.hasVideo))) {
        return false;
      }
      return true;
    }

    return rows.values.where(matches).toList()..sort((a, b) {
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
  }

  @override
  Future<MemoMergeResult> mergeMemos(List<String> ids) async {
    mergeCalls.add(List.of(ids));
    return mergeResult;
  }

  @override
  Future<List<Memo>> fetchTrashedMemos() async {
    return rows.values.where((m) => m.isDeleted).toList();
  }

  @override
  Future<Memo?> fetchMemoById(String id) async => rows[id];

  @override
  Future<void> upsertMemo(Memo memo) async {
    upsertCount++;
    final delay = writeDelay;
    if (delay != null) await Future<void>.delayed(delay);
    rows[memo.id] = memo;
  }

  @override
  Future<void> setFavorite(String id, bool isFavorite) async {
    setFavoriteCount++;
    rows[id] = rows[id]!.copyWith(isFavorite: isFavorite);
  }

  @override
  Future<void> softDeleteMemos(List<String> ids) async {
    for (final id in ids) {
      rows[id] = rows[id]!.copyWith(deletedAt: DateTime.now());
    }
  }

  @override
  Future<void> deleteMemo(String id) async {
    rows.remove(id);
  }
}

class InMemoryMemoImageRepository extends MemoImageRepository {
  final List<MemoImage> rows = [];

  @override
  Future<List<MemoImage>> fetchImagesForMemo(String memoId) async {
    return rows.where((i) => i.memoId == memoId).toList();
  }

  @override
  Future<void> insertImage(MemoImage image) async => rows.add(image);

  @override
  Future<void> deleteImage(String id) async {
    rows.removeWhere((i) => i.id == id);
  }
}

class InMemoryGenreRepository extends GenreRepository {
  InMemoryGenreRepository([List<Genre>? genres]) : genres = genres ?? [];

  final List<Genre> genres;

  @override
  Future<List<Genre>> fetchGenres() async => List.of(genres);

  @override
  Future<void> upsertGenre(Genre genre, {int sortOrder = 0}) async {
    genres.removeWhere((g) => g.id == genre.id);
    genres.add(genre);
  }

  @override
  Future<void> updateGenre(Genre genre) async {
    final index = genres.indexWhere((g) => g.id == genre.id);
    if (index >= 0) genres[index] = genre;
  }

  @override
  Future<void> deleteGenre(String id) async {
    genres.removeWhere((g) => g.id == id);
  }

  @override
  Future<int> nextSortOrder() async => genres.length;
}

/// Play 課金に接続しない。
class NoStorePurchaseService extends PurchaseService {
  @override
  Future<void> initialize() async {}
}

/// true の間、録音・再生のプラグインへの呼び出しは失敗を返す
/// (録音ファイルが壊れていて再生できない、などの状況を再現する)。
bool audioPluginsFail = false;

/// 録音・再生のプラグインは実機にしか無い。画面を出すだけのテストでは、
/// それらのチャンネルへの呼び出しを「成功(null)」で受け流す。
void stubAudioPluginChannels() {
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.allMessagesHandler = (channel, handler, message) async {
    if (channel.startsWith('xyz.luan/audioplayers') ||
        channel.startsWith('com.llfbandit.record')) {
      const codec = StandardMethodCodec();
      if (audioPluginsFail) {
        return codec.encodeErrorEnvelope(code: 'error', message: 'failed');
      }
      return codec.encodeSuccessEnvelope(null);
    }
    return handler?.call(message);
  };
}

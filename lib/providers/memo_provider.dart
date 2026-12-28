import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../data/memo_image_repository.dart';
import '../data/memo_repository.dart';
import '../models/memo.dart';
import '../services/image_service.dart';

/// ごみ箱に入れたメモを保持しておく期間。これを過ぎると自動的に完全削除
/// される。
const Duration kTrashRetention = Duration(days: 5);

/// メモ一覧・検索・ジャンル絞り込み・ごみ箱の状態を管理する。
class MemoProvider extends ChangeNotifier {
  MemoProvider({
    MemoRepository? repository,
    MemoImageRepository? imageRepository,
  }) : _repository = repository ?? MemoRepository(),
       _imageRepository = imageRepository ?? MemoImageRepository();

  final MemoRepository _repository;
  final MemoImageRepository _imageRepository;
  final _uuid = const Uuid();

  List<Memo> _memos = [];
  List<Memo> get memos => List.unmodifiable(_memos);

  List<Memo> _trashedMemos = [];
  List<Memo> get trashedMemos => List.unmodifiable(_trashedMemos);

  String? _genreFilter;
  String? get genreFilter => _genreFilter;

  bool _favoritesOnly = false;
  bool get favoritesOnly => _favoritesOnly;

  Set<MemoAttachmentFilter> _attachmentFilters = {};
  Set<MemoAttachmentFilter> get attachmentFilters =>
      Set.unmodifiable(_attachmentFilters);

  String _searchQuery = '';
  String get searchQuery => _searchQuery;

  bool _isLoading = false;
  bool get isLoading => _isLoading;

  /// まだ一度も読み込みが終わっていない間だけ true。一覧画面はこの間だけ
  /// 読み込み中の表示を出す。検索やお気に入りの切り替えのたびに一覧を
  /// 読み込み中表示に差し替えると、画面がちらつき、スクロール位置も
  /// 先頭に戻ってしまうため、2回目以降は前の一覧を出したまま差し替える。
  bool _hasLoadedOnce = false;
  bool get isInitialLoading => !_hasLoadedOnce;

  Timer? _debounce;
  int _loadSeq = 0;

  Future<void> load() async {
    // 検索の入力中など load() が続けて呼ばれると、先に始めた読み込みが
    // 後から終わって古い結果で上書きしてしまうことがある。最後に始めた
    // 読み込みの結果だけを採用する。
    final seq = ++_loadSeq;
    _isLoading = true;
    notifyListeners();
    final List<Memo> memos;
    try {
      memos = await _repository.fetchMemos(
        genreId: _genreFilter,
        searchQuery: _searchQuery,
        favoritesOnly: _favoritesOnly,
        attachmentFilters: _attachmentFilters,
      );
    } catch (_) {
      if (seq == _loadSeq) {
        _isLoading = false;
        _hasLoadedOnce = true;
        notifyListeners();
      }
      rethrow;
    }
    if (seq != _loadSeq) return;
    _memos = memos;
    _isLoading = false;
    _hasLoadedOnce = true;
    notifyListeners();
  }

  Future<void> loadTrash() async {
    _trashedMemos = await _repository.fetchTrashedMemos();
    notifyListeners();
  }

  void setGenreFilter(String? genreId) {
    _genreFilter = genreId;
    load();
  }

  void setFavoritesOnly(bool favoritesOnly) {
    _favoritesOnly = favoritesOnly;
    load();
  }

  /// 添付種別フィルタ(音声/写真/動画)を一括で設定する。複数選択可。
  void setAttachmentFilters(Set<MemoAttachmentFilter> filters) {
    _attachmentFilters = filters;
    load();
  }

  /// お気に入り・添付の絞り込みが1つでも有効か(ジャンルと検索は含まない)。
  bool get hasActiveFilters => _favoritesOnly || _attachmentFilters.isNotEmpty;

  void clearFilters() {
    _favoritesOnly = false;
    _attachmentFilters = {};
    load();
  }

  /// お気に入りの ON/OFF を切り替える。
  Future<void> toggleFavorite(Memo memo) async {
    await _repository.setFavorite(memo.id, !memo.isFavorite);
    await load();
  }

  void setSearchQuery(String query) {
    _searchQuery = query;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), load);
    notifyListeners();
  }

  Memo createDraft() {
    final now = DateTime.now();
    return Memo(
      id: _uuid.v4(),
      title: '',
      content: '',
      createdAt: now,
      updatedAt: now,
      genreId: _genreFilter == 'unassigned' ? null : _genreFilter,
    );
  }

  Future<void> saveMemo(Memo memo) async {
    await _repository.upsertMemo(memo.copyWith(updatedAt: DateTime.now()));
    await load();
  }

  /// メモをごみ箱に移動する(すぐには消えず、[kTrashRetention] の間は
  /// 「削除済み」から復元できる)。
  Future<void> deleteMemo(String id) => moveToTrash([id]);

  /// 一覧画面での複数選択削除用。
  Future<void> moveToTrash(List<String> ids) async {
    await _repository.softDeleteMemos(ids);
    await load();
  }

  /// 一覧で選んだ複数のメモを1つにまとめる。
  Future<MemoMergeResult> mergeMemos(List<String> ids) async {
    final result = await _repository.mergeMemos(ids);
    await load();
    return result;
  }

  Future<void> restoreFromTrash(String id) async {
    await _repository.restoreMemo(id);
    await loadTrash();
    await load();
  }

  /// ごみ箱から完全に削除する(録音ファイル・添付画像も削除する)。
  /// 取り消せない。
  Future<void> permanentlyDelete(String id) async {
    final memo = await _repository.fetchMemoById(id);
    final images = await _imageRepository.fetchImagesForMemo(id);
    // memo_images の行は外部キーの ON DELETE CASCADE で一緒に消えるが、
    // ファイル自体は別途消す必要があるので、消す前にパスを取っておく。
    await _repository.deleteMemo(id);
    if (memo != null && memo.hasAudio) {
      final file = File(memo.audioPath!);
      if (await file.exists()) {
        await file.delete();
      }
    }
    for (final image in images) {
      await ImageService.deleteAttachmentFile(image.path);
    }
    await loadTrash();
  }

  /// [kTrashRetention] を過ぎたごみ箱内のメモを完全に削除する。
  /// アプリ起動時に一度呼ぶ想定。
  Future<void> purgeExpiredTrash() async {
    final cutoff = DateTime.now().subtract(kTrashRetention);
    final expired = await _repository.fetchExpiredTrash(cutoff);
    for (final memo in expired) {
      final images = await _imageRepository.fetchImagesForMemo(memo.id);
      await _repository.deleteMemo(memo.id);
      if (memo.hasAudio) {
        final file = File(memo.audioPath!);
        if (await file.exists()) {
          await file.delete();
        }
      }
      for (final image in images) {
        await ImageService.deleteAttachmentFile(image.path);
      }
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }
}

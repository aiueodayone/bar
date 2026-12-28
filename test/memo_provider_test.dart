import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:memo_app/data/memo_repository.dart';
import 'package:memo_app/models/memo.dart';
import 'package:memo_app/providers/memo_provider.dart';

Memo _memo(String id) {
  final now = DateTime(2026);
  return Memo(id: id, title: id, content: '', createdAt: now, updatedAt: now);
}

/// fetchMemos() の完了タイミングをテスト側で操作できるリポジトリ。
class _ControlledRepository extends MemoRepository {
  final calls = <(String, Completer<List<Memo>>)>[];

  @override
  Future<List<Memo>> fetchMemos({
    String? genreId,
    String searchQuery = '',
    bool favoritesOnly = false,
    Set<MemoAttachmentFilter> attachmentFilters = const {},
  }) {
    final completer = Completer<List<Memo>>();
    calls.add((genreId ?? '', completer));
    return completer.future;
  }
}

void main() {
  test('when loads overlap, the result of the latest request wins even if an '
      'older one finishes later', () async {
    final repository = _ControlledRepository();
    final provider = MemoProvider(repository: repository);

    provider.setGenreFilter('old');
    provider.setGenreFilter('new');
    expect(repository.calls.map((c) => c.$1), ['old', 'new']);

    // 後から始めた方が先に終わり、古い方が遅れて終わる。
    repository.calls[1].$2.complete([_memo('from-new')]);
    await Future<void>.delayed(Duration.zero);
    repository.calls[0].$2.complete([_memo('from-old')]);
    await Future<void>.delayed(Duration.zero);

    expect(provider.memos.map((m) => m.id), ['from-new']);
  });

  test('isInitialLoading is true only until the first load finishes, so later '
      'reloads keep showing the previous list', () async {
    final repository = _ControlledRepository();
    final provider = MemoProvider(repository: repository);
    expect(provider.isInitialLoading, isTrue);

    final first = provider.load();
    repository.calls.single.$2.complete([_memo('a')]);
    await first;
    expect(provider.isInitialLoading, isFalse);

    provider.setFavoritesOnly(true);
    expect(provider.isInitialLoading, isFalse);
    expect(provider.memos.map((m) => m.id), ['a']);
  });

  test('clearFilters turns off the favourites and attachment filters', () {
    final provider = MemoProvider(repository: _ControlledRepository());
    provider.setFavoritesOnly(true);
    provider.setAttachmentFilters({MemoAttachmentFilter.audio});
    expect(provider.hasActiveFilters, isTrue);

    provider.clearFilters();

    expect(provider.hasActiveFilters, isFalse);
    expect(provider.favoritesOnly, isFalse);
    expect(provider.attachmentFilters, isEmpty);
  });
}

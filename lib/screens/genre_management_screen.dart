import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/genre.dart';
import '../providers/genre_provider.dart';
import '../providers/memo_provider.dart';
import '../widgets/genre_edit_dialog.dart';

class GenreManagementScreen extends StatelessWidget {
  const GenreManagementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final genreProvider = context.watch<GenreProvider>();

    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('ジャンルの管理')),
      body: genreProvider.genres.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(32, 32, 32, 96),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.label_outline, size: 56, color: scheme.outline),
                    const SizedBox(height: 16),
                    const Text(
                      'ジャンルはまだありません',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '右下の + から「仕事」「生活」などのジャンルを作ると、'
                      'メモを分けて探しやすくなります。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.only(bottom: 88),
              itemCount: genreProvider.genres.length,
              itemBuilder: (context, index) {
                final genre = genreProvider.genres[index];
                return ListTile(
                  contentPadding: const EdgeInsets.only(left: 20, right: 8),
                  leading: Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: genre.color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  title: Text(genre.name),
                  // 行をタップすると名前・色を編集できる。
                  onTap: () => showGenreEditDialog(context, genre: genre),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: '削除',
                    onPressed: () => _confirmDelete(context, genre),
                  ),
                );
              },
            ),
      floatingActionButton: FloatingActionButton(
        tooltip: '新しいジャンル',
        onPressed: () => showGenreEditDialog(context),
        child: const Icon(Icons.add),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Genre genre) async {
    final genreProvider = context.read<GenreProvider>();
    final memoProvider = context.read<MemoProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('ジャンルを削除しますか?'),
        content: Text('「${genre.name}」を削除します。このジャンルのメモは未分類になります。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await genreProvider.deleteGenre(genre.id);
    // 一覧をこのジャンルで絞り込んでいた場合、そのままだと存在しない
    // ジャンルで絞り込み続けて一覧が空になる。「すべて」に戻す。
    // そうでなくても、メモ側のジャンルが未分類に変わるので読み直す。
    if (memoProvider.genreFilter == genre.id) {
      memoProvider.setGenreFilter(null);
    } else {
      await memoProvider.load();
    }
  }
}

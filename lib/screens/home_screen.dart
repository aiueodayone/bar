import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/memo_repository.dart';
import '../models/memo.dart';
import '../providers/app_settings_provider.dart';
import '../providers/genre_provider.dart';
import '../providers/memo_provider.dart';
import '../widgets/banner_ad_widget.dart';
import '../widgets/genre_filter_bar.dart';
import '../widgets/memo_list_item.dart';
import 'genre_management_screen.dart';
import 'memo_edit_screen.dart';
import 'settings_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();

  // 一覧からの複数選択削除。空でなければ選択モード。
  final Set<String> _selectedIds = {};

  bool get _isSelecting => _selectedIds.isNotEmpty;

  @override
  void initState() {
    super.initState();
    // この画面が作り直されても、検索語は MemoProvider 側に残っている。入力欄が空なのに一覧だけ絞り込まれた
    // 状態にならないよう、入力欄にも戻しておく。
    _searchController.text = context.read<MemoProvider>().searchQuery;
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _toggleSelection(String id) {
    setState(() {
      if (!_selectedIds.remove(id)) {
        _selectedIds.add(id);
      }
    });
  }

  void _clearSelection() => setState(_selectedIds.clear);

  void _clearSearch() {
    _searchController.clear();
    context.read<MemoProvider>().setSearchQuery('');
  }

  void _openFilterSheet() {
    _searchFocusNode.unfocus();
    showModalBottomSheet<void>(
      context: context,
      builder: (_) => const _FilterSheet(),
    );
  }

  Future<void> _deleteSelected() async {
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$count件のメモを削除しますか?'),
        content: const Text('「削除済み」に移動します。5日以内なら設定から元に戻せます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final ids = _selectedIds.toList();
    _clearSelection();
    if (!mounted) return;
    await context.read<MemoProvider>().moveToTrash(ids);
  }

  Future<void> _mergeSelected() async {
    final count = _selectedIds.length;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('$count件のメモを1つにまとめますか?'),
        content: const Text(
          '書いた順に内容をつなげて、1つのメモにします。写真・動画・録音も'
          '引き継がれます。元のメモは個別には残りません。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('まとめる'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final ids = _selectedIds.toList();
    final messenger = ScaffoldMessenger.of(context);
    final MemoMergeResult result;
    try {
      result = await context.read<MemoProvider>().mergeMemos(ids);
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('メモをまとめられませんでした')));
      return;
    }
    switch (result) {
      case MemoMergeResult.merged:
        if (mounted) _clearSelection();
        messenger.showSnackBar(const SnackBar(content: Text('1つのメモにまとめました')));
      case MemoMergeResult.multipleRecordings:
        // 選択はそのまま残し、録音のあるメモを外してやり直せるようにする。
        messenger.showSnackBar(
          const SnackBar(
            content: Text('録音のあるメモは1件までしかまとめられません(録音は1つのメモに1つのため)'),
          ),
        );
      case MemoMergeResult.tooFewMemos:
        if (mounted) _clearSelection();
    }
  }

  void _openMemo(String? memoId) {
    _searchFocusNode.unfocus();
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => MemoEditScreen(memoId: memoId)));
  }

  @override
  Widget build(BuildContext context) {
    final memoProvider = context.watch<MemoProvider>();
    final genreProvider = context.watch<GenreProvider>();
    final adsRemoved = context.watch<AppSettingsProvider>().adsRemoved;
    final scheme = Theme.of(context).colorScheme;
    final hasSearchText = memoProvider.searchQuery.trim().isNotEmpty;

    return PopScope<Object?>(
      // 選択中や検索中に「戻る」でいきなりアプリが閉じないよう、
      // まず選択・検索を解除する。
      canPop: !_isSelecting && !hasSearchText,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        if (_isSelecting) {
          _clearSelection();
        } else {
          _clearSearch();
        }
      },
      child: Scaffold(
        appBar: _isSelecting
            ? AppBar(
                leading: IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: '選択を解除',
                  onPressed: _clearSelection,
                ),
                title: Text('${_selectedIds.length}件選択中'),
                actions: [
                  // 2件以上選んでいるときだけ「まとめる」を出す。
                  if (_selectedIds.length >= 2)
                    TextButton.icon(
                      icon: const Icon(Icons.call_merge, size: 20),
                      label: const Text('まとめる'),
                      onPressed: _mergeSelected,
                    ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: '削除',
                    onPressed: _deleteSelected,
                  ),
                  const SizedBox(width: 4),
                ],
              )
            : AppBar(
                titleSpacing: 20,
                title: const Text(
                  '手もとメモ',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
                ),
                actions: [
                  IconButton(
                    icon: const Icon(Icons.settings_outlined),
                    tooltip: '設定',
                    onPressed: () {
                      _searchFocusNode.unfocus();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (_) => const SettingsScreen(),
                        ),
                      );
                    },
                  ),
                  const SizedBox(width: 8),
                ],
              ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: _SearchField(
                controller: _searchController,
                focusNode: _searchFocusNode,
                onChanged: memoProvider.setSearchQuery,
                onClear: _clearSearch,
                filterActive: memoProvider.hasActiveFilters,
                onOpenFilters: _openFilterSheet,
              ),
            ),
            GenreFilterBar(
              genres: genreProvider.genres,
              selectedGenreId: memoProvider.genreFilter,
              onSelected: memoProvider.setGenreFilter,
              onManageGenres: () {
                _searchFocusNode.unfocus();
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => const GenreManagementScreen(),
                  ),
                );
              },
            ),
            if (memoProvider.hasActiveFilters)
              _ActiveFilters(provider: memoProvider),
            const SizedBox(height: 8),
            Expanded(
              child: memoProvider.isInitialLoading
                  ? const Center(child: CircularProgressIndicator())
                  : memoProvider.memos.isEmpty
                  ? _EmptyState(
                      searchQuery: memoProvider.searchQuery.trim(),
                      filtersActive: memoProvider.hasActiveFilters,
                      genreSelected: memoProvider.genreFilter != null,
                      onClearFilters: memoProvider.clearFilters,
                    )
                  : ListView.separated(
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      // 最後の行が「+」ボタンの下に隠れないようにする。
                      padding: const EdgeInsets.only(bottom: 88),
                      itemCount: memoProvider.memos.length,
                      separatorBuilder: (_, _) => Divider(
                        height: 1,
                        indent: 70,
                        endIndent: 16,
                        color: scheme.outlineVariant.withValues(alpha: 0.7),
                      ),
                      itemBuilder: (context, index) {
                        final memo = memoProvider.memos[index];
                        return MemoListItem(
                          memo: memo,
                          genre: genreProvider.byId(memo.genreId),
                          searchQuery: memoProvider.searchQuery,
                          selectionMode: _isSelecting,
                          selected: _selectedIds.contains(memo.id),
                          onToggleFavorite: () =>
                              memoProvider.toggleFavorite(memo),
                          onTap: () {
                            if (_isSelecting) {
                              _toggleSelection(memo.id);
                              return;
                            }
                            _openMemo(memo.id);
                          },
                          onLongPress: () => _toggleSelection(memo.id),
                        );
                      },
                    ),
            ),
          ],
        ),
        // バナー広告は body の Column に含めず bottomNavigationBar に置く。
        // こうすると Scaffold が FloatingActionButton をその上に自動で
        // 余白を取って配置してくれるので、「+」ボタンが広告と重なる問題が
        // 起きない(body 内に広告を置くと、FAB は body の座標系ではなく
        // Scaffold 全体を基準に浮くため、広告と重なってしまう)。
        bottomNavigationBar: adsRemoved ? null : const BannerAdWidget(),
        floatingActionButton: _isSelecting
            ? null
            : FloatingActionButton(
                tooltip: '新しいメモ',
                onPressed: () => _openMemo(null),
                child: const Icon(Icons.add),
              ),
      ),
    );
  }
}

/// 常に見えている検索欄。右端に絞り込み(お気に入り・添付)の入口を置く。
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
    required this.filterActive,
    required this.onOpenFilters,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final bool filterActive;
  final VoidCallback onOpenFilters;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 46,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const SizedBox(width: 12),
          Icon(Icons.search, size: 21, color: scheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              onChanged: onChanged,
              textInputAction: TextInputAction.search,
              style: const TextStyle(fontSize: 15.5),
              decoration: InputDecoration(
                hintText: 'メモを検索',
                hintStyle: TextStyle(color: scheme.onSurfaceVariant),
                border: InputBorder.none,
                isCollapsed: true,
              ),
            ),
          ),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) {
              if (value.text.isEmpty) return const SizedBox.shrink();
              return IconButton(
                icon: const Icon(Icons.close, size: 20),
                tooltip: '検索をクリア',
                visualDensity: VisualDensity.compact,
                onPressed: onClear,
              );
            },
          ),
          IconButton(
            icon: Badge(
              isLabelVisible: filterActive,
              smallSize: 8,
              backgroundColor: scheme.primary,
              child: Icon(
                Icons.tune,
                size: 21,
                color: filterActive ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
            tooltip: '絞り込み',
            onPressed: onOpenFilters,
          ),
          const SizedBox(width: 2),
        ],
      ),
    );
  }
}

/// いま効いている絞り込みを、検索欄の下に小さく並べる。
/// 一覧が短い理由が一目で分かり、その場で1つずつ外せる。
class _ActiveFilters extends StatelessWidget {
  const _ActiveFilters({required this.provider});

  final MemoProvider provider;

  @override
  Widget build(BuildContext context) {
    final filters = provider.attachmentFilters;
    void removeAttachment(MemoAttachmentFilter filter) {
      provider.setAttachmentFilters({...filters}..remove(filter));
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            if (provider.favoritesOnly)
              _ActiveFilterTag(
                label: 'お気に入り',
                onRemove: () => provider.setFavoritesOnly(false),
              ),
            for (final filter in MemoAttachmentFilter.values)
              if (filters.contains(filter))
                _ActiveFilterTag(
                  label: '${_attachmentFilterLabel(filter)}あり',
                  onRemove: () => removeAttachment(filter),
                ),
          ],
        ),
      ),
    );
  }
}

class _ActiveFilterTag extends StatelessWidget {
  const _ActiveFilterTag({required this.label, required this.onRemove});

  final String label;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onRemove,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 5, 8, 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSecondaryContainer,
                ),
              ),
              const SizedBox(width: 4),
              Icon(Icons.close, size: 15, color: scheme.onSecondaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}

String _attachmentFilterLabel(MemoAttachmentFilter filter) {
  return switch (filter) {
    MemoAttachmentFilter.audio => '音声',
    MemoAttachmentFilter.image => '写真',
    MemoAttachmentFilter.video => '動画',
  };
}

IconData _attachmentFilterIcon(MemoAttachmentFilter filter) {
  return switch (filter) {
    MemoAttachmentFilter.audio => Icons.mic_none,
    MemoAttachmentFilter.image => Icons.image_outlined,
    MemoAttachmentFilter.video => Icons.videocam_outlined,
  };
}

/// お気に入り・添付の種類による絞り込みをまとめたシート。
/// 切り替えるとすぐ後ろの一覧に反映される。
class _FilterSheet extends StatelessWidget {
  const _FilterSheet();

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<MemoProvider>();
    final scheme = Theme.of(context).colorScheme;
    final filters = provider.attachmentFilters;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    '絞り込み',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                  ),
                ),
                TextButton(
                  onPressed: provider.hasActiveFilters
                      ? provider.clearFilters
                      : null,
                  child: const Text('リセット'),
                ),
              ],
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('お気に入りだけ表示'),
              value: provider.favoritesOnly,
              onChanged: provider.setFavoritesOnly,
            ),
            const SizedBox(height: 8),
            Text(
              '添付のあるメモだけ表示',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children: [
                for (final filter in MemoAttachmentFilter.values)
                  FilterChip(
                    avatar: Icon(
                      _attachmentFilterIcon(filter),
                      size: 18,
                      color: filters.contains(filter)
                          ? scheme.onSecondaryContainer
                          : scheme.onSurfaceVariant,
                    ),
                    label: Text(_attachmentFilterLabel(filter)),
                    selected: filters.contains(filter),
                    onSelected: (selected) {
                      final next = {...filters};
                      if (selected) {
                        next.add(filter);
                      } else {
                        next.remove(filter);
                      }
                      provider.setAttachmentFilters(next);
                    },
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '複数選ぶと、どれか1つでも付いているメモを表示します。',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.searchQuery,
    required this.filtersActive,
    required this.genreSelected,
    required this.onClearFilters,
  });

  final String searchQuery;
  final bool filtersActive;
  final bool genreSelected;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    final IconData icon;
    final String title;
    final String? detail;
    if (searchQuery.isNotEmpty) {
      icon = Icons.search_off;
      title = '「$searchQuery」に一致するメモがありません';
      detail = 'ひらがな・カタカナの違いは区別せずに検索しています。';
    } else if (filtersActive) {
      icon = Icons.filter_alt_off_outlined;
      title = '条件に合うメモがありません';
      detail = null;
    } else if (genreSelected) {
      icon = Icons.notes;
      title = 'このジャンルにはメモがありません';
      detail = '右下の + から、このジャンルのメモを作成できます。';
    } else {
      icon = Icons.edit_note;
      title = 'まだメモがありません';
      detail = '右下の + から、文字や音声でメモを残せます。';
    }

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(32, 24, 32, 96),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 56, color: scheme.outline),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface,
              ),
            ),
            if (detail != null) ...[
              const SizedBox(height: 6),
              Text(
                detail,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (filtersActive && searchQuery.isEmpty) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: onClearFilters,
                child: const Text('絞り込みを解除'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

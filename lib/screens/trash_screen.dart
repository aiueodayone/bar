import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/memo.dart';
import '../providers/memo_provider.dart';

/// 「削除済み」ボックス。ごみ箱に入れたメモを、保存期限([kTrashRetention])
/// が来るまでの間、復元・完全削除できる。
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key});

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  @override
  void initState() {
    super.initState();
    context.read<MemoProvider>().loadTrash();
  }

  Future<void> _restore(Memo memo) async {
    await context.read<MemoProvider>().restoreFromTrash(memo.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('メモを元に戻しました')));
  }

  Future<void> _permanentlyDelete(Memo memo) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('完全に削除しますか?'),
        content: const Text('この操作は取り消せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    if (!mounted) return;
    await context.read<MemoProvider>().permanentlyDelete(memo.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('完全に削除しました')));
  }

  String _expiryText(Memo memo) {
    final expiresAt = memo.deletedAt!.add(kTrashRetention);
    final remaining = expiresAt.difference(DateTime.now());
    if (remaining.inHours < 24) {
      return 'まもなく完全に削除されます';
    }
    return 'あと${remaining.inDays}日で完全に削除されます';
  }

  @override
  Widget build(BuildContext context) {
    final trashed = context.watch<MemoProvider>().trashedMemos;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('削除済みのメモ')),
      body: trashed.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_outline, size: 56, color: scheme.outline),
                    const SizedBox(height: 16),
                    const Text(
                      '削除済みのメモはありません',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '削除したメモは5日間ここに残り、元に戻せます。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              itemCount: trashed.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, indent: 20, endIndent: 16),
              itemBuilder: (context, index) {
                final memo = trashed[index];
                final preview = memo.content
                    .replaceAll(RegExp(r'\s+'), ' ')
                    .trim();
                final displayTitle = memo.title.isNotEmpty
                    ? memo.title
                    : (preview.isNotEmpty ? preview : '(無題のメモ)');
                return ListTile(
                  contentPadding: const EdgeInsets.only(left: 20, right: 4),
                  title: Text(
                    displayTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(_expiryText(memo)),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () => _restore(memo),
                        child: const Text('元に戻す'),
                      ),
                      PopupMenuButton<void>(
                        tooltip: 'その他',
                        itemBuilder: (context) => [
                          PopupMenuItem(
                            onTap: () => _permanentlyDelete(memo),
                            child: const Text('完全に削除'),
                          ),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

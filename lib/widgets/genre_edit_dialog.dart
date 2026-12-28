import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/genre.dart';
import '../providers/genre_provider.dart';

const List<Color> kGenreColors = [
  Colors.red,
  Colors.pink,
  Colors.purple,
  Colors.deepPurple,
  Colors.indigo,
  Colors.blue,
  Colors.teal,
  Colors.green,
  Colors.lightGreen,
  Colors.amber,
  Colors.orange,
  Colors.brown,
  Colors.blueGrey,
];

/// ジャンルの新規作成・編集ダイアログを表示する。
/// 保存された場合は作成/更新後の [Genre] を、キャンセル時は null を返す。
Future<Genre?> showGenreEditDialog(BuildContext context, {Genre? genre}) {
  return showDialog<Genre?>(
    context: context,
    builder: (_) => _GenreEditDialog(genre: genre),
  );
}

/// 入力欄の状態(TextEditingController)はこのウィジェットが持ち、画面から
/// 完全に外れたときに破棄する。以前はダイアログを閉じた直後に呼び出し側で
/// 破棄していたが、閉じるアニメーションの間はまだ入力欄が描かれているため、
/// 破棄済みの状態を使ってしまいエラーになっていた。
class _GenreEditDialog extends StatefulWidget {
  const _GenreEditDialog({required this.genre});

  final Genre? genre;

  @override
  State<_GenreEditDialog> createState() => _GenreEditDialogState();
}

class _GenreEditDialogState extends State<_GenreEditDialog> {
  late final TextEditingController _nameController = TextEditingController(
    text: widget.genre?.name ?? '',
  );
  late Color _selectedColor = widget.genre?.color ?? kGenreColors.first;
  bool _saving = false;
  String? _errorText;

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    // 保存中にもう一度押されても、同じジャンルを2つ作らない。
    if (_saving) return;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _errorText = 'ジャンル名を入力してください');
      return;
    }
    setState(() => _saving = true);
    final genreProvider = context.read<GenreProvider>();
    final existing = widget.genre;
    final Genre saved;
    try {
      if (existing == null) {
        saved = await genreProvider.addGenre(name, _selectedColor);
      } else {
        await genreProvider.renameGenre(existing, name, _selectedColor);
        saved = existing.copyWith(name: name, color: _selectedColor);
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _errorText = '保存できませんでした。もう一度お試しください';
      });
      return;
    }
    if (mounted) Navigator.of(context).pop(saved);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.genre == null ? '新しいジャンル' : 'ジャンルを編集'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _nameController,
              autofocus: true,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _save(),
              onChanged: (_) {
                if (_errorText != null) setState(() => _errorText = null);
              },
              decoration: InputDecoration(
                labelText: 'ジャンル名',
                errorText: _errorText,
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final color in kGenreColors)
                  GestureDetector(
                    onTap: () => setState(() => _selectedColor = color),
                    child: CircleAvatar(
                      backgroundColor: color,
                      radius: 16,
                      child: _selectedColor.toARGB32() == color.toARGB32()
                          ? const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 18,
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('キャンセル'),
        ),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('保存'),
        ),
      ],
    );
  }
}

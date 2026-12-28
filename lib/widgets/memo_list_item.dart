import 'package:flutter/material.dart';

import '../models/genre.dart';
import '../models/memo.dart';
import '../utils/kana.dart';
import '../utils/memo_date.dart';

/// メモ一覧の1行。
///
/// 文字(タイトル・本文の出だし)を主役にし、色はジャンルの小さな点と
/// お気に入りの星だけに絞っている。以前は色付きの丸アイコン・星・
/// 添付アイコン・日時・ジャンル名が1行に並び、タイトルが途中で切れて
/// 目的のメモを探しづらかったため。
class MemoListItem extends StatelessWidget {
  const MemoListItem({
    super.key,
    required this.memo,
    required this.genre,
    required this.onTap,
    required this.onLongPress,
    this.onToggleFavorite,
    this.selectionMode = false,
    this.selected = false,
    this.searchQuery = '',
  });

  final Memo memo;
  final Genre? genre;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  /// 選択モード中は星ボタン自体を出さないので、その間は null でよい。
  final VoidCallback? onToggleFavorite;

  /// 一覧が複数選択モードのとき true。左端をチェックマークに切り替える。
  final bool selectionMode;
  final bool selected;

  /// 検索中の語。一致した箇所を目立たせ、本文の途中で一致した場合は
  /// その前後を抜き出して表示する(どこが引っかかったのか分かるように)。
  final String searchQuery;

  /// 左端のアイコン。複数種類が付いていても1つしか出せないため、
  /// 動画 > 写真 > 音声 > (何も無ければ)テキスト の優先順で決める。
  IconData get _primaryIcon {
    if (memo.hasVideo) return Icons.videocam_outlined;
    if (memo.hasImage) return Icons.image_outlined;
    if (memo.hasAudio) return Icons.mic_none;
    return Icons.notes;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = memo.content.replaceAll(RegExp(r'\s+'), ' ').trim();
    final hasTitle = memo.title.isNotEmpty;
    final displayTitle = hasTitle
        ? memo.title
        : (content.isNotEmpty ? content : '(無題のメモ)');
    final preview = hasTitle ? _previewAroundMatch(content) : '';

    final attachmentIcons = <IconData>[
      if (memo.hasAudio) Icons.mic_none,
      if (memo.hasImage) Icons.image_outlined,
      if (memo.hasVideo) Icons.videocam_outlined,
    ];

    final titleStyle = TextStyle(
      fontSize: 16,
      fontWeight: FontWeight.w600,
      height: 1.35,
      color: scheme.onSurface,
    );
    final previewStyle = TextStyle(
      fontSize: 14,
      height: 1.4,
      color: scheme.onSurfaceVariant,
    );
    final metaStyle = TextStyle(
      fontSize: 12.5,
      height: 1.3,
      color: scheme.onSurfaceVariant,
    );

    return Material(
      color: selected
          ? scheme.secondaryContainer.withValues(alpha: 0.55)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Row(
            children: [
              _Leading(
                icon: _primaryIcon,
                selectionMode: selectionMode,
                selected: selected,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      _highlight(displayTitle, titleStyle, scheme),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (preview.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text.rich(
                        _highlight(preview, previewStyle, scheme),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        if (genre != null) ...[
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: genre!.color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              genre!.name,
                              style: metaStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Text(
                          formatMemoListDate(memo.updatedAt),
                          style: metaStyle,
                        ),
                        // 左端のアイコンで1種類は示しているので、添付が
                        // 2種類以上あるときだけ、内訳をここに並べる。
                        if (attachmentIcons.length >= 2) ...[
                          const SizedBox(width: 10),
                          for (final icon in attachmentIcons)
                            Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: Icon(
                                icon,
                                size: 15,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (selectionMode)
                const SizedBox(width: 12)
              else
                IconButton(
                  icon: Icon(
                    memo.isFavorite
                        ? Icons.star_rounded
                        : Icons.star_border_rounded,
                  ),
                  color: memo.isFavorite
                      ? const Color(0xFFF2A900)
                      : scheme.outline.withValues(alpha: 0.55),
                  tooltip: memo.isFavorite ? 'お気に入りを解除' : 'お気に入りに登録',
                  onPressed: onToggleFavorite,
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// 本文のうち一覧に出す部分。検索語が本文の後ろの方で一致した場合は、
  /// 先頭ではなく一致箇所の少し手前から切り出す。
  String _previewAroundMatch(String content) {
    final query = normalizeForSearch(searchQuery.trim());
    if (query.isEmpty) return content;
    final normalized = normalizeForSearch(content);
    if (normalized.length != content.length) return content;
    final index = normalized.indexOf(query);
    if (index <= 12) return content;
    var cut = index - 8;
    // 絵文字などサロゲートペアの後半から切り出すと不正な文字列になり、
    // 描画時に例外になるので、その場合は1つ手前(ペアの先頭)から切る。
    final unit = content.codeUnitAt(cut);
    if (unit >= 0xDC00 && unit <= 0xDFFF) cut -= 1;
    return '…${content.substring(cut)}';
  }

  TextSpan _highlight(String text, TextStyle style, ColorScheme scheme) {
    final query = normalizeForSearch(searchQuery.trim());
    if (query.isEmpty) return TextSpan(text: text, style: style);

    // 正規化(かな・大文字小文字の統一)で文字数が変わらないときだけ、
    // 正規化後の位置を元の文字列にそのまま当てはめられる。
    final normalized = normalizeForSearch(text);
    if (normalized.length != text.length) {
      return TextSpan(text: text, style: style);
    }

    final highlightStyle = style.copyWith(
      color: scheme.onSecondaryContainer,
      backgroundColor: scheme.secondaryContainer,
      fontWeight: FontWeight.w700,
    );
    final spans = <TextSpan>[];
    var start = 0;
    while (true) {
      final index = normalized.indexOf(query, start);
      if (index < 0) break;
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + query.length),
          style: highlightStyle,
        ),
      );
      start = index + query.length;
    }
    if (start < text.length) spans.add(TextSpan(text: text.substring(start)));
    return TextSpan(style: style, children: spans);
  }
}

class _Leading extends StatelessWidget {
  const _Leading({
    required this.icon,
    required this.selectionMode,
    required this.selected,
  });

  final IconData icon;
  final bool selectionMode;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    if (selectionMode) {
      return Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: selected ? scheme.primary : Colors.transparent,
          shape: BoxShape.circle,
          border: Border.all(
            color: selected ? scheme.primary : scheme.outline,
            width: 1.5,
          ),
        ),
        child: selected
            ? Icon(Icons.check, color: scheme.onPrimary, size: 22)
            : null,
      );
    }
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(icon, color: scheme.onSurfaceVariant, size: 21),
    );
  }
}

import 'package:flutter/material.dart';

import '../models/genre.dart';

/// ホーム画面上部に表示するジャンル絞り込みの一覧(横スクロール)。
/// selectedGenreId: null = すべて, 'unassigned' = 未分類, それ以外はジャンルID。
class GenreFilterBar extends StatelessWidget {
  const GenreFilterBar({
    super.key,
    required this.genres,
    required this.selectedGenreId,
    required this.onSelected,
    required this.onManageGenres,
  });

  final List<Genre> genres;
  final String? selectedGenreId;
  final ValueChanged<String?> onSelected;
  final VoidCallback onManageGenres;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: 38,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          _GenrePill(
            label: 'すべて',
            selected: selectedGenreId == null,
            onTap: () => onSelected(null),
          ),
          const SizedBox(width: 8),
          _GenrePill(
            label: '未分類',
            selected: selectedGenreId == 'unassigned',
            onTap: () => onSelected('unassigned'),
          ),
          for (final genre in genres) ...[
            const SizedBox(width: 8),
            _GenrePill(
              label: genre.name,
              color: genre.color,
              selected: selectedGenreId == genre.id,
              onTap: () => onSelected(genre.id),
            ),
          ],
          const SizedBox(width: 8),
          Tooltip(
            message: 'ジャンルを編集',
            child: Material(
              color: Colors.transparent,
              shape: StadiumBorder(
                side: BorderSide(color: scheme.outlineVariant),
              ),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: onManageGenres,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.edit_outlined,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '編集',
                        style: TextStyle(
                          fontSize: 13.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GenrePill extends StatelessWidget {
  const _GenrePill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.color,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? scheme.secondaryContainer : scheme.surfaceContainer,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (color != null) ...[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? scheme.onSecondaryContainer
                        : scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

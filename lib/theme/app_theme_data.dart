import 'package:flutter/material.dart';

const String _kFontFamily = 'NotoSansJP';

/// アクセント(主ボタン・選択中の状態)の元になる色。
const Color _kAccentSeed = Colors.teal;

/// アプリ全体の見た目(配色・文字・部品の形)をまとめて決める。
///
/// 方針: 画面の面(背景・カード・区切り)は無彩色にして、色は1色の
/// アクセント(主ボタン・選択中の状態)とジャンルの小さな点だけに絞る。
/// 色やアイコンが多いと目的のメモが埋もれて探しづらくなるため。
ThemeData buildAppTheme(Brightness brightness) {
  final isDark = brightness == Brightness.dark;
  final seeded = ColorScheme.fromSeed(
    seedColor: _kAccentSeed,
    brightness: brightness,
  );

  // fromSeed はアクセントの色を背景やカードにもうっすら混ぜるが、画面全体に
  // 色味が付いて落ち着かないので、面の色だけ無彩色に差し替える。
  final scheme = seeded.copyWith(
    surface: isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF),
    onSurface: isDark ? const Color(0xFFEDEDEF) : const Color(0xFF1B1C1F),
    onSurfaceVariant: isDark
        ? const Color(0xFF9B9DA3)
        : const Color(0xFF686C73),
    surfaceContainerLowest: isDark
        ? const Color(0xFF000000)
        : const Color(0xFFFFFFFF),
    surfaceContainerLow: isDark
        ? const Color(0xFF121214)
        : const Color(0xFFF7F7F8),
    surfaceContainer: isDark
        ? const Color(0xFF19191C)
        : const Color(0xFFF2F2F4),
    surfaceContainerHigh: isDark
        ? const Color(0xFF232327)
        : const Color(0xFFEBEBEE),
    surfaceContainerHighest: isDark
        ? const Color(0xFF2D2D32)
        : const Color(0xFFE3E3E7),
    outline: isDark ? const Color(0xFF63656B) : const Color(0xFF9A9DA4),
    outlineVariant: isDark ? const Color(0xFF2A2B2F) : const Color(0xFFE6E6EA),
    surfaceTint: Colors.transparent,
  );

  // ダイアログやシートなど、背景の上に浮かぶ面の色。黒背景の上に黒だと
  // 境目が分からないので、ダークモードでは一段明るくする。
  final raisedSurface = isDark ? scheme.surfaceContainer : scheme.surface;

  TextStyle text(double size, FontWeight weight, Color color, {double? h}) {
    return TextStyle(
      fontFamily: _kFontFamily,
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: h,
    );
  }

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    fontFamily: _kFontFamily,
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: text(20, FontWeight.w700, scheme.onSurface),
    ),
    dividerTheme: DividerThemeData(
      color: scheme.outlineVariant,
      thickness: 1,
      space: 1,
    ),
    listTileTheme: ListTileThemeData(
      iconColor: scheme.onSurfaceVariant,
      titleTextStyle: text(16, FontWeight.w500, scheme.onSurface),
      subtitleTextStyle: text(
        13,
        FontWeight.w400,
        scheme.onSurfaceVariant,
        h: 1.45,
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: scheme.surfaceContainer,
      selectedColor: scheme.secondaryContainer,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      showCheckmark: false,
      labelStyle: text(14, FontWeight.w500, scheme.onSurface),
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
      elevation: 2,
      highlightElevation: 3,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: raisedSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      titleTextStyle: text(18, FontWeight.w700, scheme.onSurface, h: 1.4),
      contentTextStyle: text(
        14.5,
        FontWeight.w400,
        scheme.onSurfaceVariant,
        h: 1.6,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: raisedSurface,
      modalBackgroundColor: raisedSurface,
      showDragHandle: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: isDark ? scheme.surfaceContainerHigh : scheme.surface,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
  );
}

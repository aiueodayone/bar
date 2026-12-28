/// 一覧に出す日時。新しいものほど具体的に、古いものほど短く表す
/// (「2026/12/28 09:31」を全行に並べると数字だらけで読みにくいため)。
String formatMemoListDate(DateTime date, {DateTime? now}) {
  final n = now ?? DateTime.now();
  // 日付の差は UTC の暦日どうしで数える(現地時刻のまま引き算すると、
  // 夏時間の切り替え日に1日が23時間になり、差が1日ずれることがある)。
  final daysAgo = DateTime.utc(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime.utc(date.year, date.month, date.day)).inDays;
  if (daysAgo == 0) return '今日 ${_hourMinute(date)}';
  if (daysAgo == 1) return '昨日 ${_hourMinute(date)}';
  if (date.year == n.year) return '${date.month}月${date.day}日';
  return '${date.year}年${date.month}月${date.day}日';
}

/// メモ編集画面などに出す、省略しない日時。
String formatMemoFullDate(DateTime date) {
  return '${date.year}年${date.month}月${date.day}日 ${_hourMinute(date)}';
}

String _hourMinute(DateTime date) {
  return '${date.hour}:${date.minute.toString().padLeft(2, '0')}';
}

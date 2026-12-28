import 'package:flutter_test/flutter_test.dart';

import 'package:memo_app/utils/memo_date.dart';

void main() {
  final now = DateTime(2026, 12, 28, 9, 30);

  test('today and yesterday show the time', () {
    expect(
      formatMemoListDate(DateTime(2026, 12, 28, 0, 5), now: now),
      '今日 0:05',
    );
    expect(
      formatMemoListDate(DateTime(2026, 12, 27, 23, 59), now: now),
      '昨日 23:59',
    );
  });

  test('"yesterday" is decided by calendar day, not by 24 hours', () {
    // 10時間前でも日付が変わっていれば「昨日」。
    expect(
      formatMemoListDate(DateTime(2026, 12, 27, 23, 30), now: now),
      startsWith('昨日'),
    );
    // 2日前は時刻ではなく日付で表す。
    expect(
      formatMemoListDate(DateTime(2026, 12, 26, 12, 0), now: now),
      '12月26日',
    );
  });

  test('other years include the year', () {
    expect(
      formatMemoListDate(DateTime(2025, 3, 4, 8, 0), now: now),
      '2025年3月4日',
    );
  });

  test('a date slightly in the future (clock changes) still formats', () {
    expect(
      formatMemoListDate(DateTime(2026, 12, 29, 8, 0), now: now),
      '12月29日',
    );
  });
}

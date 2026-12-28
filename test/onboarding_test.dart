import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:memo_app/screens/onboarding_screen.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('OnboardingScreen paginates through all pages', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: OnboardingScreen()));

    expect(find.text('思いついたら、\nそのまま書く'), findsOneWidget);
    expect(find.text('次へ'), findsOneWidget);
    expect(find.text('スキップ'), findsOneWidget);

    await tester.tap(find.text('次へ'));
    await tester.pumpAndSettle();
    expect(find.text('あとから、\n1つにまとめる'), findsOneWidget);

    // 最後のページでは「次へ」が「はじめる」に変わる。
    await tester.tap(find.text('次へ'));
    await tester.pumpAndSettle();
    expect(find.text('メモは、\nあなたの端末の中だけ'), findsOneWidget);
    expect(find.text('次へ'), findsNothing);
    expect(find.text('はじめる'), findsOneWidget);
  });
}

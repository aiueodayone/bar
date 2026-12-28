import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';

import 'package:memo_app/providers/app_lock_provider.dart';
import 'package:memo_app/screens/app_lock_screen.dart';
import 'package:memo_app/services/app_lock_service.dart';
import 'package:memo_app/widgets/app_lock_gate.dart';

class _FakeLockService extends AppLockService {
  _FakeLockService({this.enabled = true});

  final bool enabled;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<bool> verifyMainPassword(String password) async => password == 'pw';
}

void main() {
  Future<void> pumpApp(WidgetTester tester, {bool lockEnabled = true}) async {
    final navigatorKey = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) =>
            AppLockProvider(service: _FakeLockService(enabled: lockEnabled))
              ..init(),
        child: MaterialApp(
          navigatorKey: navigatorKey,
          builder: (context, child) =>
              AppLockGate(navigatorKey: navigatorKey, child: child!),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          const Scaffold(body: Center(child: Text('編集中の画面'))),
                    ),
                  ),
                  child: const Text('一覧の画面'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> unlock(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField), 'pw');
    await tester.tap(find.text('ロック解除'));
    await tester.pumpAndSettle();
  }

  Future<void> sendToBackgroundAndBack(WidgetTester tester) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
  }

  testWidgets('without app lock, the app becomes visible and usable as soon '
      'as the lock setting has been read (nothing else has to rebuild it)', (
    tester,
  ) async {
    await pumpApp(tester, lockEnabled: false);

    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.text('一覧の画面').hitTestable(), findsOneWidget);

    await tester.tap(find.text('一覧の画面'));
    await tester.pumpAndSettle();
    expect(find.text('編集中の画面').hitTestable(), findsOneWidget);
  });

  testWidgets('on launch the lock screen covers the app until the right '
      'password is entered', (tester) async {
    await pumpApp(tester);

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.text('一覧の画面').hitTestable(), findsNothing);

    await tester.enterText(find.byType(TextField), 'wrong');
    await tester.tap(find.text('ロック解除'));
    await tester.pumpAndSettle();
    expect(find.byType(AppLockScreen), findsOneWidget);

    await unlock(tester);
    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.text('一覧の画面').hitTestable(), findsOneWidget);
  });

  testWidgets('returning from the background with another screen open shows '
      'the lock screen ON TOP of that screen, and unlocking brings the same '
      'screen back', (tester) async {
    await pumpApp(tester);
    await unlock(tester);
    await tester.tap(find.text('一覧の画面'));
    await tester.pumpAndSettle();
    expect(find.text('編集中の画面').hitTestable(), findsOneWidget);

    await sendToBackgroundAndBack(tester);

    // ロック画面がいちばん上にあり、下の画面は見えも触れもしない。
    expect(find.byType(AppLockScreen).hitTestable(), findsOneWidget);
    expect(find.text('編集中の画面').hitTestable(), findsNothing);

    await unlock(tester);
    expect(find.byType(AppLockScreen), findsNothing);
    expect(find.text('編集中の画面').hitTestable(), findsOneWidget);
  });

  testWidgets('the back button cannot dismiss the lock screen', (tester) async {
    await pumpApp(tester);
    await unlock(tester);
    await sendToBackgroundAndBack(tester);
    expect(find.byType(AppLockScreen), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.byType(AppLockScreen), findsOneWidget);
    expect(find.text('一覧の画面').hitTestable(), findsNothing);
  });
}

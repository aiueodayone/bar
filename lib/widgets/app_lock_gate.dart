import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../providers/app_lock_provider.dart';
import '../screens/app_lock_screen.dart';

/// アプリロックが有効なときに、起動時とバックグラウンド復帰時に
/// [AppLockScreen] を割り込ませる。
///
/// ロック画面は「いちばん上の画面」として積む。以前はホーム画面と
/// 差し替えていたが、それだとメモ編集や設定など別の画面を開いたまま
/// アプリを離れた場合に、ロック画面がその画面の下に隠れてしまい、
/// パスワードなしで中身が見えてしまっていた。上に積む形なら、下の画面の
/// 状態(編集中の内容など)もそのまま保たれる。
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.navigatorKey,
    required this.child,
  });

  /// [MaterialApp.navigatorKey] に渡しているのと同じキー。
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  late final AppLockProvider _lock = context.read<AppLockProvider>();
  Route<void>? _lockRoute;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lock.addListener(_onLockChanged);
    _syncLockRoute();
  }

  @override
  void dispose() {
    _lock.removeListener(_onLockChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // バックグラウンドに退避したタイミングで再ロックする。他人に端末を
    // 渡した/置き忘れた場合でも、次にアプリを開く際は必ずパスワードを
    // 要求するようにするため。
    if (state == AppLifecycleState.paused) {
      _lock.lock();
    }
  }

  void _onLockChanged() {
    if (!mounted) return;
    _syncLockRoute();
    // ロック画面を積む/外す必要が無かった場合でも必ず描き直す。設定の
    // 読み込みが済んだ(isInitialized が true になった)ことを build() の
    // 目隠しに反映させるため。これが無いと、ロックを使っていない利用者
    // では目隠しが外れるきっかけが無く、画面が無地のまま操作できない。
    setState(() {});
  }

  /// ロック状態に合わせて、ロック画面を積む/外す。
  void _syncLockRoute() {
    if (!mounted) return;
    final navigator = widget.navigatorKey.currentState;
    if (_lock.isLocked) {
      if (_lockRoute != null) return;
      if (navigator == null) {
        // 起動直後でまだ画面の土台が出来ていない。1フレーム後にやり直す
        // (それまでは build() の目隠しが中身を隠している)。
        WidgetsBinding.instance.addPostFrameCallback((_) => _onLockChanged());
        return;
      }
      final route = PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        reverseTransitionDuration: Duration.zero,
        pageBuilder: (_, _, _) => PopScope<Object?>(
          // 「戻る」でロック画面を閉じられないようにする。代わりに
          // アプリを離れる(ホーム画面に戻る)。
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) SystemNavigator.pop();
          },
          child: const AppLockScreen(),
        ),
      );
      _lockRoute = route;
      navigator.push(route);
    } else {
      final route = _lockRoute;
      if (route == null) return;
      _lockRoute = null;
      if (route.isActive) navigator?.removeRoute(route);
    }
  }

  @override
  Widget build(BuildContext context) {
    // ロックが必要か分かるまで、またはロック画面を積み終えるまでの間は、
    // 中身が一瞬でも見えないよう無地で覆っておく。
    final hideContent =
        !_lock.isInitialized || (_lock.isLocked && _lockRoute == null);
    return Stack(
      children: [
        widget.child,
        if (hideContent)
          Positioned.fill(
            child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor),
          ),
      ],
    );
  }
}

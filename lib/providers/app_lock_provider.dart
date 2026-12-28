import 'package:flutter/foundation.dart';

import '../services/app_lock_service.dart';

/// アプリロック(起動時・バックグラウンド復帰時のパスワード要求)の
/// 状態を管理する。
class AppLockProvider extends ChangeNotifier {
  AppLockProvider({AppLockService? service})
    : _service = service ?? AppLockService();

  final AppLockService _service;

  bool _isEnabled = false;
  bool get isEnabled => _isEnabled;

  bool _isUnlocked = true;

  /// ロック画面を表示すべきかどうか。
  bool get isLocked => _isEnabled && !_isUnlocked;

  /// 設定の読み込みが済んだかどうか。済むまではロックが必要か分からない
  /// ので、その間はアプリの中身を表示しない(起動直後に一瞬メモ一覧が
  /// 見えてしまうのを防ぐ)。
  bool _isInitialized = false;
  bool get isInitialized => _isInitialized;

  Future<void> init() async {
    try {
      _isEnabled = await _service.isEnabled();
      _isUnlocked = !_isEnabled;
    } finally {
      _isInitialized = true;
      notifyListeners();
    }
  }

  /// アプリロックを有効にする(初回設定)。この場では既にアプリの中に
  /// いるユーザーなので、設定直後は解錠済み扱いにする。
  Future<void> enable({
    required String mainPassword,
    required String secretQuestion,
    required String secretAnswer,
  }) async {
    await _service.setUp(
      mainPassword: mainPassword,
      secretQuestion: secretQuestion,
      secretAnswer: secretAnswer,
    );
    _isEnabled = true;
    _isUnlocked = true;
    notifyListeners();
  }

  Future<void> disable() async {
    await _service.disable();
    _isEnabled = false;
    _isUnlocked = true;
    notifyListeners();
  }

  /// 現在のメインパスワードで照合が取れた場合のみパスワードを変更する。
  Future<bool> changePassword({
    required String currentMainPassword,
    required String newMainPassword,
    required String newSecretQuestion,
    required String newSecretAnswer,
  }) async {
    final ok = await _service.verifyMainPassword(currentMainPassword);
    if (!ok) return false;
    await _service.setUp(
      mainPassword: newMainPassword,
      secretQuestion: newSecretQuestion,
      secretAnswer: newSecretAnswer,
    );
    return true;
  }

  /// 状態を変更せずにメインパスワードを照合するだけ。ロック解除を伴わない
  /// 確認(ロックを無効化する前・パスワードを変更する前など)に使う。
  Future<bool> verifyMainPassword(String password) {
    return _service.verifyMainPassword(password);
  }

  /// 復旧画面に表示する、設定済みの秘密の質問。未設定なら null。
  Future<String?> getSecretQuestion() {
    return _service.getSecretQuestion();
  }

  Future<bool> unlock(String password) async {
    final ok = await _service.verifyMainPassword(password);
    if (ok) {
      _isUnlocked = true;
      notifyListeners();
    }
    return ok;
  }

  /// 秘密の質問の答えで認証できれば、メインパスワードを差し替えて
  /// 解錠する。
  Future<bool> recoverWithSecretAnswer({
    required String secretAnswer,
    required String newMainPassword,
  }) async {
    final ok = await _service.verifySecretAnswer(secretAnswer);
    if (!ok) return false;
    await _service.resetMainPassword(newMainPassword);
    _isUnlocked = true;
    notifyListeners();
    return true;
  }

  /// バックグラウンドに退避した際などに呼び、次回は再度パスワードを
  /// 要求するようにする。
  void lock() {
    if (!_isEnabled || !_isUnlocked) return;
    _isUnlocked = false;
    notifyListeners();
  }
}

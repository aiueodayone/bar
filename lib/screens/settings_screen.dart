import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../data/genre_repository.dart';
import '../data/memo_repository.dart';
import '../providers/app_lock_provider.dart';
import '../providers/app_settings_provider.dart';
import '../providers/genre_provider.dart';
import '../providers/memo_provider.dart';
import '../services/ad_consent_service.dart';
import '../services/backup_service.dart';
import '../services/export_service.dart';
import '../widgets/app_lock_setup_dialog.dart';
import '../widgets/simple_password_prompt_dialog.dart';
import 'genre_management_screen.dart';
import 'privacy_info_screen.dart';
import 'theme_selection_screen.dart';
import 'trash_screen.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  /// バックアップの作成・復元は(特に動画添付を含む場合)ZIP圧縮や
  /// AES-GCM暗号化で数秒かかることがある。何も表示しないと固まって
  /// 見えてしまうため、処理中はこの操作ブロック用ダイアログを出す。
  /// バックボタンでも閉じられないようにし(canPop: false)、必ず
  /// 呼び出し側の navigator.pop() だけで閉じる前提を保証する。
  static void _showBlockingProgressDialog(
    BuildContext context,
    String message,
  ) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 16),
              Expanded(child: Text(message)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportAllMemos(BuildContext context) async {
    final memos = await MemoRepository().fetchMemos();
    final genres = await GenreRepository().fetchGenres();
    if (!context.mounted) return;
    if (memos.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('エクスポートするメモがありません')));
      return;
    }
    await ExportService().exportAllMemos(memos, genres);
  }

  Future<void> _createBackup(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    _showBlockingProgressDialog(
      context,
      'バックアップを作成しています…\n写真や動画が多いと数分かかることがあります',
    );
    try {
      final (bytes, fileName) = await BackupService().createBackupBytes();
      navigator.pop();
      // 共有シートではなく「保存先を選ぶ」ダイアログ(SAF の
      // ACTION_CREATE_DOCUMENT)を使う。ここには Google ドライブや端末の
      // ストレージなど保存先のみが並び、LINE 等のメッセージ/SNSアプリは
      // 選択肢に出てこないため、誤って他人に送ってしまう心配がない。
      final savedUri = await FilePicker.saveFile(
        dialogTitle: 'バックアップの保存先を選択',
        fileName: fileName,
        bytes: bytes,
        mimeType: 'application/zip',
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
      if (!context.mounted) return;
      if (savedUri != null) {
        messenger.showSnackBar(const SnackBar(content: Text('バックアップを保存しました')));
      }
    } catch (_) {
      navigator.pop();
      if (!context.mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('バックアップの作成に失敗しました')));
    }
  }

  Future<void> _restoreBackup(BuildContext context) async {
    final PlatformFile? picked;
    try {
      picked = await FilePicker.pickFile(
        dialogTitle: 'バックアップファイルを選択',
        type: FileType.custom,
        allowedExtensions: ['zip'],
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('ファイルを選択できませんでした')));
      return;
    }
    if (picked == null) return;

    if (!context.mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('バックアップから復元しますか?'),
        content: const Text(
          '選択したバックアップの内容を読み込みます。既存のメモは削除されず、'
          '同じメモがあれば上書き、無ければ追加されます。\n\n'
          '写真・動画が多く含まれる場合、復元に数十秒〜数分かかることが'
          'あります。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('キャンセル'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('復元する'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    if (!context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);
    final memoProvider = context.read<MemoProvider>();
    final genreProvider = context.read<GenreProvider>();

    _showBlockingProgressDialog(
      context,
      'バックアップから復元しています…\n写真や動画が多いと数分かかることがあります',
    );
    try {
      final bytes = await picked.readAsBytes();
      final (memoCount, genreCount) = await BackupService().restoreFromBackup(
        bytes,
      );
      await genreProvider.load();
      await memoProvider.load();
      navigator.pop();
      messenger.showSnackBar(
        SnackBar(content: Text('メモ $memoCount 件、ジャンル $genreCount 件を復元しました')),
      );
    } on UnsupportedBackupVersionException catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on InvalidBackupFileException catch (e) {
      navigator.pop();
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      navigator.pop();
      messenger.showSnackBar(const SnackBar(content: Text('復元に失敗しました')));
    }
  }

  Future<void> _enableAppLock(BuildContext context) async {
    final result = await showAppLockSetupDialog(context, title: 'アプリロックを設定');
    if (result == null) return; // キャンセル
    final (mainPassword, secretQuestion, secretAnswer) = result;
    if (!context.mounted) return;
    await context.read<AppLockProvider>().enable(
      mainPassword: mainPassword,
      secretQuestion: secretQuestion,
      secretAnswer: secretAnswer,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('アプリロックを設定しました')));
  }

  Future<void> _disableAppLock(BuildContext context) async {
    final password = await showSimplePasswordPromptDialog(
      context,
      title: 'アプリロックを解除',
      message: '現在のメインパスワードを入力してください。',
      confirmLabel: '解除する',
    );
    if (password == null) return; // キャンセル
    if (!context.mounted) return;
    final provider = context.read<AppLockProvider>();
    final ok = await provider.verifyMainPassword(password);
    if (!context.mounted) return;
    if (!ok) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('パスワードが正しくありません')));
      return;
    }
    await provider.disable();
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('アプリロックを解除しました')));
  }

  Future<void> _changeAppLockPassword(BuildContext context) async {
    final currentPassword = await showSimplePasswordPromptDialog(
      context,
      title: 'パスワードの変更',
      message: '現在のメインパスワードを入力してください。',
      confirmLabel: '次へ',
    );
    if (currentPassword == null) return; // キャンセル

    if (!context.mounted) return;
    final provider = context.read<AppLockProvider>();
    final currentOk = await provider.verifyMainPassword(currentPassword);
    if (!context.mounted) return;
    if (!currentOk) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('パスワードが正しくありません')));
      return;
    }

    final result = await showAppLockSetupDialog(context, title: '新しいパスワードを設定');
    if (result == null) return; // キャンセル
    final (newMainPassword, newSecretQuestion, newSecretAnswer) = result;

    if (!context.mounted) return;
    final changed = await context.read<AppLockProvider>().changePassword(
      currentMainPassword: currentPassword,
      newMainPassword: newMainPassword,
      newSecretQuestion: newSecretQuestion,
      newSecretAnswer: newSecretAnswer,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(changed ? 'パスワードを変更しました' : 'パスワードの変更に失敗しました')),
    );
  }

  Future<void> _restorePurchases(BuildContext context) async {
    final settings = context.read<AppSettingsProvider>();
    await settings.restorePurchases();
    // タップしても何も起きなかったように見えないよう、確認自体は完了した
    // ことをフィードバックする(該当する購入があれば、このあと画面上の
    // 「広告は削除されています」等の表示が反応的に切り替わる)。
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('購入情報を確認しました')));
  }

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<AppSettingsProvider>();
    final appLock = context.watch<AppLockProvider>();
    final scheme = Theme.of(context).colorScheme;
    final chevron = Icon(Icons.chevron_right, color: scheme.outline);

    void open(Widget screen) {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => screen));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('設定')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          const _SectionHeader('表示'),
          ListTile(
            leading: const Icon(Icons.palette_outlined),
            title: const Text('テーマ'),
            subtitle: Text(settings.currentTheme.name),
            trailing: chevron,
            onTap: () => open(const ThemeSelectionScreen()),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.dark_mode_outlined),
            title: const Text('ダークモード'),
            value: settings.darkModeEnabled,
            onChanged: settings.setDarkModeEnabled,
          ),
          const _SectionHeader('メモの整理'),
          ListTile(
            leading: const Icon(Icons.label_outline),
            title: const Text('ジャンルの管理'),
            trailing: chevron,
            onTap: () => open(const GenreManagementScreen()),
          ),
          ListTile(
            leading: const Icon(Icons.delete_outline),
            title: const Text('削除済みのメモ'),
            subtitle: const Text('削除から5日間は元に戻せます'),
            trailing: chevron,
            onTap: () => open(const TrashScreen()),
          ),
          const _SectionHeader('バックアップ'),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('バックアップを作成'),
            subtitle: const Text('メモ・録音・写真・動画を1つのファイルに保存'),
            onTap: () => _createBackup(context),
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore),
            title: const Text('バックアップから復元'),
            subtitle: const Text('保存したファイルからメモを戻す'),
            onTap: () => _restoreBackup(context),
          ),
          ListTile(
            leading: const Icon(Icons.ios_share),
            title: const Text('全メモをテキストで書き出す'),
            subtitle: const Text('ジャンルごとにまとめて共有'),
            onTap: () => _exportAllMemos(context),
          ),
          const _SectionHeader('セキュリティ'),
          SwitchListTile(
            secondary: const Icon(Icons.lock_outline),
            title: const Text('アプリロック'),
            subtitle: const Text('起動時にパスワードを求める'),
            value: appLock.isEnabled,
            onChanged: (value) =>
                value ? _enableAppLock(context) : _disableAppLock(context),
          ),
          if (appLock.isEnabled)
            ListTile(
              leading: const Icon(Icons.password),
              title: const Text('パスワードを変更'),
              trailing: chevron,
              onTap: () => _changeAppLockPassword(context),
            ),
          const _SectionHeader('広告'),
          if (settings.adsRemoved)
            const ListTile(
              leading: Icon(Icons.check_circle_outline),
              title: Text('広告は表示されません'),
              subtitle: Text('ご購入ありがとうございます'),
            )
          else ...[
            ListTile(
              leading: const Icon(Icons.block),
              title: const Text('広告を非表示にする'),
              subtitle: Text(
                settings.canPurchase
                    ? '買い切り ${settings.removeAdsPrice ?? ''}'
                    : 'ストアに接続できませんでした',
              ),
              trailing: FilledButton.tonal(
                onPressed: settings.canPurchase
                    ? () => settings.buyRemoveAds()
                    : null,
                child: const Text('購入'),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.restore),
              title: const Text('購入を復元'),
              onTap: () => _restorePurchases(context),
            ),
            // EU・英国など同意取得が必要な地域の利用者には、同意内容を後から
            // 変更できる入口を常に用意しておく必要がある(Google の要件)。
            // それ以外の地域では UMP が「不要」と返すので表示されない。
            ValueListenableBuilder<bool>(
              valueListenable: AdConsentService.instance.privacyOptionsRequired,
              builder: (context, isRequired, _) {
                if (!isRequired) return const SizedBox.shrink();
                return ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('広告のプライバシー設定'),
                  subtitle: const Text('広告表示に関する同意内容を確認・変更'),
                  onTap: () =>
                      AdConsentService.instance.showPrivacyOptionsForm(),
                );
              },
            ),
          ],
          const _SectionHeader('このアプリについて'),
          ListTile(
            leading: const Icon(Icons.privacy_tip_outlined),
            title: const Text('データの取り扱い'),
            subtitle: const Text('録音やメモは端末の外に送信されません'),
            trailing: chevron,
            onTap: () => open(const PrivacyInfoScreen()),
          ),
          const AboutListTile(
            icon: Icon(Icons.info_outline),
            applicationName: '手もとメモ',
            applicationVersion: '1.0.0',
            aboutBoxChildren: [
              Text('声も文字も、すぐ記録。広告に邪魔されず、音声メモ・文字起こし・ジャンル分類・検索ができるメモアプリです。'),
              SizedBox(height: 16),
              Text(
                'オフライン音声認識には Vosk(alphacephei.com)を使用しています。'
                '(Apache License 2.0)',
                style: TextStyle(fontSize: 12),
              ),
              Text(
                '使用しているすべてのオープンソースライブラリのライセンスは'
                '「ライセンスを表示」から確認できます。',
                style: TextStyle(fontSize: 12),
              ),
            ],
            child: Text('バージョン情報・ライセンス'),
          ),
        ],
      ),
    );
  }
}

/// 設定項目のまとまりごとの小見出し。
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 6),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: Theme.of(context).colorScheme.primary,
        ),
      ),
    );
  }
}

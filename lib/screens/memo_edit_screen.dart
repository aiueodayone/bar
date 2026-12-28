import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart' show Amplitude;
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../data/memo_image_repository.dart';
import '../data/memo_repository.dart';
import '../models/genre.dart';
import '../models/memo.dart';
import '../models/memo_image.dart';
import '../providers/app_settings_provider.dart';
import '../providers/genre_provider.dart';
import '../providers/memo_provider.dart';
import '../services/audio_service.dart';
import '../services/export_service.dart';
import '../services/image_service.dart';
import '../services/playback_service.dart';
import '../services/transcription_service.dart';
import '../utils/memo_date.dart';
import '../widgets/banner_ad_widget.dart';
import '../widgets/genre_edit_dialog.dart';
import '../widgets/recording_waveform.dart';

class MemoEditScreen extends StatefulWidget {
  const MemoEditScreen({super.key, this.memoId});

  /// null の場合は新規作成。
  final String? memoId;

  @override
  State<MemoEditScreen> createState() => _MemoEditScreenState();
}

class _MemoEditScreenState extends State<MemoEditScreen> {
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  final _contentFocusNode = FocusNode();
  final _repository = MemoRepository();
  final _imageRepository = MemoImageRepository();
  final _audioService = AudioService();
  final _imageService = ImageService();
  final _playbackService = PlaybackService();
  final _transcriptionService = TranscriptionService();
  final _exportService = ExportService();
  final _uuid = const Uuid();

  Memo? _original;
  bool _isLoading = true;
  bool _saved = false;
  // 保存中の二重実行と、画面を閉じ始めた後の再実行を防ぐ。保存ボタンを
  // 素早く2回押すと保存→画面を閉じる処理が2回走り、一覧画面まで閉じて
  // しまう(真っ黒な画面になる)ことがあるため。
  bool _isSaving = false;
  bool _isClosing = false;
  // _autosaveBeforeLeavingApp が、まだ一度も保存されていなかった新規
  // メモの行を先行して作った場合に true。_save() 側で「結局何も
  // 追加されなかった」場合の後始末に使う。
  bool _createdMemoRow = false;
  String? _selectedGenreId;
  bool _isFavorite = false;

  String? _audioPath;
  int? _audioDurationMs;
  String? _initialAudioPath;

  bool _isRecording = false;

  List<MemoImage> _images = [];
  List<MemoImage> _initialImages = [];
  Set<String> _initialImageIds = {};
  bool _isPickingImages = false;
  // この画面で写真・動画を追加/削除したか。
  bool _attachmentsChanged = false;
  // 動画サムネイルは生成に多少時間がかかるため、画像IDごとにFutureを
  // キャッシュしておく。build() のたびに新しい Future を作ってしまうと、
  // 生成済みでもそのたびに FutureBuilder が一瞬ローディング表示に戻って
  // ちらつく。
  final Map<String, Future<String?>> _videoThumbnailFutures = {};

  bool _isPlaying = false;
  // 一時停止中かどうか。再生ボタンで「続きから」再開するために持つ
  // (これが無いと、一時停止のあと必ず最初から再生し直しになる)。
  bool _isPaused = false;
  StreamSubscription<void>? _playbackCompleteSub;

  bool _isTranscribing = false;
  bool _isDownloadingModel = false;
  double _downloadProgress = 0;

  @override
  void initState() {
    super.initState();
    _load();
    // 再生位置(onPositionChanged)は高頻度に更新されるため、画面全体を
    // 再ビルドしないよう _PlaybackSlider 側で個別に購読・保持する。
    _playbackCompleteSub = _playbackService.onComplete.listen((_) {
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
        _isPaused = false;
      });
    });
  }

  Future<void> _load() async {
    if (widget.memoId != null) {
      final memo = await _repository.fetchMemoById(widget.memoId!);
      if (memo != null) {
        _original = memo;
        _titleController.text = memo.title;
        _contentController.text = memo.content;
        _selectedGenreId = memo.genreId;
        _audioPath = memo.audioPath;
        _audioDurationMs = memo.audioDurationMs;
        _initialAudioPath = memo.audioPath;
        _isFavorite = memo.isFavorite;
        final images = await _imageRepository.fetchImagesForMemo(memo.id);
        _images = List.of(images);
        _initialImages = List.of(images);
        _initialImageIds = images.map((i) => i.id).toSet();
      }
    } else {
      final draft = context.read<MemoProvider>().createDraft();
      _original = draft;
      _selectedGenreId = draft.genreId;
    }
    if (!mounted) return;
    if (_original == null) {
      // 開こうとしたメモが既に無い(完全に削除された等)。このまま画面を
      // 出すと保存も戻るもできず操作不能になるので、すぐ閉じて知らせる。
      _isClosing = true;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.of(context).pop();
      messenger.showSnackBar(const SnackBar(content: Text('このメモは見つかりませんでした')));
      return;
    }
    setState(() => _isLoading = false);
  }

  @override
  void dispose() {
    _playbackCompleteSub?.cancel();
    if (!_saved && _audioPath != null && _audioPath != _initialAudioPath) {
      _audioService.deleteFile(_audioPath!);
    }
    if (!_saved) {
      for (final image in _images) {
        if (!_initialImageIds.contains(image.id)) {
          _imageService.deleteFile(image.path);
        }
      }
    }
    _titleController.dispose();
    _contentController.dispose();
    _contentFocusNode.dispose();
    _audioService.dispose();
    _playbackService.dispose();
    _transcriptionService.dispose();
    super.dispose();
  }

  /// 利用者に見せるエラー文。StateError は「Bad state: 」という英語の
  /// 前置きが付くので、中身のメッセージだけを取り出す。
  String _describe(Object error) {
    return error is StateError ? error.message : error.toString();
  }

  Future<void> _toggleRecording() async {
    if (_isRecording) {
      final (path, durationMs) = await _audioService.stop();
      if (!mounted) return;
      setState(() {
        _isRecording = false;
        if (path != null) {
          _audioPath = path;
          _audioDurationMs = durationMs;
        }
      });
      return;
    }

    try {
      await _audioService.start();
      setState(() => _isRecording = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('録音を開始できませんでした: ${_describe(e)}')),
        );
      }
    }
  }

  Future<void> _confirmDeleteAudio() async {
    if (_audioPath == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('録音を削除しますか?'),
        content: const Text('この操作は取り消せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _deleteAudio();
  }

  Future<void> _deleteAudio() async {
    if (_audioPath == null) return;
    await _playbackService.stop();
    if (_audioPath != _initialAudioPath) {
      await _audioService.deleteFile(_audioPath!);
    }
    setState(() {
      _audioPath = null;
      _audioDurationMs = null;
      _isPlaying = false;
      _isPaused = false;
    });
  }

  Future<void> _togglePlayback() async {
    if (_audioPath == null) return;
    if (_isPlaying) {
      await _playbackService.pause();
      if (!mounted) return;
      setState(() {
        _isPlaying = false;
        _isPaused = true;
      });
    } else {
      if (_isPaused) {
        await _playbackService.resume();
      } else {
        await _playbackService.play(_audioPath!);
      }
      if (!mounted) return;
      setState(() {
        _isPlaying = true;
        _isPaused = false;
      });
    }
  }

  Future<void> _transcribe() async {
    if (_audioPath == null) return;

    final modelReady = await _transcriptionService.isModelReady();
    if (!mounted) return;
    if (!modelReady) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('文字起こしモデルのダウンロード'),
          content: const Text(
            '初回のみ、オフライン音声認識用の日本語モデル(約50MB)を'
            'ダウンロードします。ダウンロード後は完全にオフラインで'
            '文字起こしできます。データ通信量がかかるため、Wi-Fi環境での'
            'ダウンロードをおすすめします。\n\n'
            'この文字起こしは端末内で処理されるため、あなたの音声が'
            '外部に送信されたり、AIの学習に使われたりすることはありません。'
            'ダウンロードしますか?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('キャンセル'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('ダウンロード'),
            ),
          ],
        ),
      );
      if (proceed != true) return;

      setState(() {
        _isDownloadingModel = true;
        _downloadProgress = 0;
      });
      try {
        await _transcriptionService.ensureModelReady(
          onProgress: (p) {
            if (mounted) setState(() => _downloadProgress = p);
          },
        );
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('ダウンロードに失敗しました: ${_describe(e)}')),
          );
        }
        setState(() => _isDownloadingModel = false);
        return;
      }
      setState(() => _isDownloadingModel = false);
    }

    setState(() => _isTranscribing = true);
    try {
      final text = await _transcriptionService.transcribeWavFile(_audioPath!);
      if (text.isNotEmpty) {
        final current = _contentController.text;
        _contentController.text = current.isEmpty ? text : '$current\n$text';
        _contentController.selection = TextSelection.collapsed(
          offset: _contentController.text.length,
        );
      } else if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('文字起こし結果が空でした')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('文字起こしに失敗しました: ${_describe(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _isTranscribing = false);
    }
  }

  Future<void> _save() async {
    if (_isSaving || _isClosing) return;
    _isSaving = true;
    try {
      await _saveAndClose();
    } finally {
      _isSaving = false;
    }
  }

  Future<void> _saveAndClose() async {
    final original = _original;
    if (original == null) return;

    // 録音中のまま保存・戻るをした場合、録音を止めて今回の保存に含める
    // (止めずに画面を閉じると、その録音は保存されないまま失われる)。
    if (_isRecording) {
      final (path, durationMs) = await _audioService.stop();
      _isRecording = false;
      if (path != null) {
        _audioPath = path;
        _audioDurationMs = durationMs;
      }
      if (mounted) setState(() {});
    }
    if (!mounted) return;
    final memoProvider = context.read<MemoProvider>();

    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    if (title.isEmpty &&
        content.isEmpty &&
        _audioPath == null &&
        _images.isEmpty) {
      // カメラ/ギャラリーを開く前の自動保存(_autosaveBeforeLeavingApp)で
      // 空のメモ行が既に作られてしまっている場合、そのまま画面を閉じると
      // 空のメモが一覧に残ってしまう。何も選ばずキャンセルした場合が
      // これにあたるので、後始末として削除しておく。
      if (_createdMemoRow) {
        // 追加してすぐ削除した画像・動画があれば(DB行はメモ削除の
        // ON DELETE CASCADE で消えるが)ファイルは個別に消す必要がある。
        for (final image in _initialImages) {
          await _imageService.deleteFile(image.path);
        }
        await _repository.deleteMemo(original.id);
      } else if (widget.memoId != null) {
        // 既存のメモの中身をすべて消して戻った場合。空のメモを一覧に
        // 残しても意味がないので「削除済み」に移す(消す前の内容のまま
        // 入るので、間違えて消した場合は元に戻せる)。以前はここで何も
        // せず閉じていたため、消したはずの内容が黙って元に戻っていた。
        final messenger = ScaffoldMessenger.of(context);
        _saved = true;
        await memoProvider.deleteMemo(original.id);
        messenger.showSnackBar(
          const SnackBar(content: Text('空になったメモを「削除済み」に移動しました')),
        );
      }
      _close();
      return;
    }

    final genreId = _existingGenreId();

    // 既存のメモを開いて何も変えずに戻っただけなら保存しない。保存すると
    // 更新日時が今の時刻になり、見ただけのメモが一覧の先頭に移動して
    // 「いつ書いたメモか」も分からなくなってしまう。
    final contentUnchanged =
        widget.memoId != null &&
        !_createdMemoRow &&
        !_attachmentsChanged &&
        title == original.title &&
        content == original.content &&
        genreId == original.genreId &&
        _audioPath == original.audioPath;

    try {
      if (contentUnchanged) {
        // お気に入りだけ変えた場合は、更新日時を変えずに星だけ反映する。
        if (_isFavorite != original.isFavorite) {
          await memoProvider.toggleFavorite(original);
        }
      } else {
        await memoProvider.saveMemo(
          original.copyWith(
            title: title,
            content: content,
            genreId: genreId,
            clearGenre: genreId == null,
            audioPath: _audioPath,
            audioDurationMs: _audioDurationMs,
            clearAudio: _audioPath == null,
            isFavorite: _isFavorite,
          ),
        );
        await _persistImageChanges();
      }
    } catch (e) {
      // 保存が失敗しても無反応に見えないよう、必ず利用者に伝える。
      // ここで画面を閉じてしまうと入力内容がそのまま失われるので、
      // 閉じずに編集画面に留まらせる(再試行できるように)。
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存に失敗しました: ${_describe(e)}')));
      }
      return;
    }

    _saved = true;
    _close();
  }

  /// 選択中のジャンル。既に削除されたジャンルを指している場合は未分類
  /// (null)として扱う(存在しないジャンルのまま保存しようとすると
  /// データベースの制約で保存自体が失敗するため)。
  String? _existingGenreId() {
    return context.read<GenreProvider>().byId(_selectedGenreId)?.id;
  }

  void _close() {
    if (!mounted || _isClosing) return;
    _isClosing = true;
    Navigator.of(context).pop();
  }

  /// 編集中に追加・削除した画像を確定させる。既存の画像で一覧から
  /// 消したものは DB 行とファイルの両方を削除し、新しく追加したものは
  /// DB に登録する。
  Future<void> _persistImageChanges() async {
    final currentIds = _images.map((i) => i.id).toSet();
    for (final removed in _initialImages) {
      if (currentIds.contains(removed.id)) continue;
      await _imageRepository.deleteImage(removed.id);
      await _imageService.deleteFile(removed.path);
    }
    for (final image in _images) {
      if (_initialImageIds.contains(image.id)) continue;
      await _imageRepository.insertImage(image);
    }
  }

  /// 写真・動画の追加方法(撮影 / ギャラリー)を選ぶシート。
  Future<void> _pickImagesFromButton() async {
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('写真を撮影'),
              onTap: () => Navigator.of(sheetContext).pop('photo_camera'),
            ),
            ListTile(
              leading: const Icon(Icons.videocam_outlined),
              title: const Text('動画を撮影'),
              onTap: () => Navigator.of(sheetContext).pop('video_camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('写真をギャラリーから選ぶ'),
              onTap: () => Navigator.of(sheetContext).pop('photo_gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.video_library_outlined),
              title: const Text('動画をギャラリーから選ぶ'),
              onTap: () => Navigator.of(sheetContext).pop('video_gallery'),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    await _pickImages(source);
  }

  /// カメラでの撮影(特に動画)はマイクも使うため、音声メモの録音中に
  /// 開いてしまうと録音がカメラアプリ側に横取りされて壊れる恐れがある。
  Future<void> _pickImages(String source) async {
    final original = _original;
    if (original == null) return;
    if (_isRecording) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('録音中は写真・動画を追加できません')));
      return;
    }

    // カメラ/ギャラリーを開いている間は他アプリが前面に出るため、端末の
    // メモリ状況によってはこのアプリのプロセスごと一時的に破棄され、
    // 戻ってきたときに編集中の内容(このメモ自体や、直前に追加した
    // 別の写真・動画)が失われることがある(特にカメラ撮影で起きやすい)。
    // それを防ぐため、ピッカーを開く前に現在の内容を先に保存しておく。
    await _autosaveBeforeLeavingApp();

    setState(() => _isPickingImages = true);
    try {
      final picked = <XFile>[];
      var type = MemoAttachmentType.image;
      switch (source) {
        case 'photo_camera':
          final file = await _imageService.pickFromCamera();
          if (file != null) picked.add(file);
        case 'video_camera':
          type = MemoAttachmentType.video;
          final file = await _imageService.pickVideoFromCamera();
          if (file != null) picked.add(file);
        case 'video_gallery':
          type = MemoAttachmentType.video;
          final file = await _imageService.pickVideoFromGallery();
          if (file != null) picked.add(file);
        default:
          picked.addAll(await _imageService.pickFromGallery());
      }
      for (final file in picked) {
        final path = await _imageService.importImage(file);
        final image = MemoImage(
          id: _uuid.v4(),
          memoId: original.id,
          path: path,
          sortOrder: _images.length,
          createdAt: DateTime.now(),
          type: type,
        );
        // _save() まで待たず、ピッカーから戻った直後にすぐ DB にも
        // 書き込んでおく。理由は上と同じ: 続けてもう1つ(写真の次に動画、
        // など)追加しようとカメラ/ギャラリーを再度開いた際に状態が
        // 失われても、既に追加したものまで一緒に消えないようにするため。
        await _imageRepository.insertImage(image);
        _attachmentsChanged = true;
        _images.add(image);
        _initialImages.add(image);
        _initialImageIds.add(image.id);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('追加できませんでした: $e')));
      }
    } finally {
      if (mounted) setState(() => _isPickingImages = false);
    }
  }

  /// 外部アプリ(カメラ・ギャラリー)を開く直前に、現在編集中の内容を
  /// 保存しておく。プロセスが一時的に破棄されても、ここまでの入力・
  /// 添付が失われないようにするための保険。
  Future<void> _autosaveBeforeLeavingApp() async {
    final original = _original;
    if (original == null) return;
    // 新規メモでまだ一度も保存されていない場合、ここで先行して行を
    // 作ることになる。結局何も追加されなかったときに空のメモとして
    // 残ってしまわないよう、_save() 側で後始末できるように記録しておく。
    if (widget.memoId == null && !_saved) {
      _createdMemoRow = true;
    }
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    final genreId = _existingGenreId();
    final memo = original.copyWith(
      title: title,
      content: content,
      genreId: genreId,
      clearGenre: genreId == null,
      audioPath: _audioPath,
      audioDurationMs: _audioDurationMs,
      clearAudio: _audioPath == null,
      isFavorite: _isFavorite,
    );
    try {
      await context.read<MemoProvider>().saveMemo(memo);
    } catch (_) {
      // 自動保存に失敗しても、ここでは通知せずにピッカーの起動は
      // 続行する(最終的な保存は _save() 側でも試みられ、失敗すれば
      // そちらでエラー表示される)。
    }
  }

  Future<void> _removeImage(MemoImage image) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(image.isVideo ? '動画を削除しますか?' : '画像を削除しますか?'),
        content: const Text('この操作は取り消せません。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    if (!_initialImageIds.contains(image.id)) {
      await _imageService.deleteFile(image.path);
    }
    _videoThumbnailFutures.remove(image.id);
    setState(() {
      _attachmentsChanged = true;
      _images.removeWhere((i) => i.id == image.id);
    });
  }

  Future<String?> _videoThumbnailFuture(MemoImage image) {
    return _videoThumbnailFutures.putIfAbsent(
      image.id,
      () => _imageService.ensureVideoThumbnail(image.path),
    );
  }

  Future<void> _viewImage(MemoImage image) async {
    // 音声メモを再生中に画像/動画ビューアーを開くと、動画の音声と二重に
    // 鳴ってしまう(動画には自前の音声がある)ため、先に止めておく。
    if (_isPlaying) {
      await _playbackService.pause();
      if (mounted) {
        setState(() {
          _isPlaying = false;
          _isPaused = true;
        });
      }
    }
    if (!mounted) return;
    if (image.isVideo) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (_) => _VideoPlayerPage(image.path)));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            iconTheme: const IconThemeData(color: Colors.white),
          ),
          body: Center(
            child: InteractiveViewer(child: Image.file(File(image.path))),
          ),
        ),
      ),
    );
  }

  Memo _currentMemoSnapshot() {
    return _original!.copyWith(
      title: _titleController.text.trim(),
      content: _contentController.text.trim(),
      audioPath: _audioPath,
      audioDurationMs: _audioDurationMs,
      clearAudio: _audioPath == null,
    );
  }

  Future<void> _shareMemo() async {
    final title = _titleController.text.trim();
    final content = _contentController.text.trim();
    final hasText = title.isNotEmpty || content.isNotEmpty;
    final hasAudio = _audioPath != null;
    final hasAttachments = _images.isNotEmpty;
    if (!hasText && !hasAudio && !hasAttachments) return;

    var shareText = hasText;
    var shareAudio = hasAudio;
    var shareAttachments = hasAttachments;

    // 選べる種類が2つ以上あるときだけ、何を共有するか選ばせる
    // (テキストだけ、音声だけ、のように1種類しかなければ即座に共有する)。
    final optionCount = [
      hasText,
      hasAudio,
      hasAttachments,
    ].where((v) => v).length;
    if (optionCount > 1) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: const Text('共有する内容を選択'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (hasText)
                  CheckboxListTile(
                    value: shareText,
                    title: const Text('テキスト(タイトル・本文)'),
                    onChanged: (v) =>
                        setDialogState(() => shareText = v ?? false),
                  ),
                if (hasAudio)
                  CheckboxListTile(
                    value: shareAudio,
                    title: const Text('音声メモ'),
                    onChanged: (v) =>
                        setDialogState(() => shareAudio = v ?? false),
                  ),
                if (hasAttachments)
                  CheckboxListTile(
                    value: shareAttachments,
                    title: Text('写真・動画(${_images.length}件)'),
                    onChanged: (v) =>
                        setDialogState(() => shareAttachments = v ?? false),
                  ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(false),
                child: const Text('キャンセル'),
              ),
              FilledButton(
                onPressed: (shareText || shareAudio || shareAttachments)
                    ? () => Navigator.of(dialogContext).pop(true)
                    : null,
                child: const Text('共有'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
    }

    if (!mounted) return;
    final genre = context.read<GenreProvider>().byId(_selectedGenreId);
    final memo = _currentMemoSnapshot();
    try {
      await _exportService.shareMemo(
        memo: memo,
        genre: genre,
        includeText: shareText,
        includeAudio: shareAudio,
        images: shareAttachments ? _images : const [],
      );
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('共有できませんでした')));
      }
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('このメモを削除しますか?'),
        content: const Text('「削除済み」に移動します。5日以内なら設定から元に戻せます。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('キャンセル'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('削除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || _isClosing) return;
    if (_isRecording) {
      await _audioService.cancel();
      _isRecording = false;
    }
    // この画面で録り直した(まだメモに保存していない)録音は、メモごと
    // 削除するなら不要。消さないとファイルだけが端末に残り続ける。
    final audioPath = _audioPath;
    if (audioPath != null && audioPath != _initialAudioPath) {
      await _playbackService.stop();
      await _audioService.deleteFile(audioPath);
    }
    if (!mounted) return;
    _saved = true;
    await context.read<MemoProvider>().deleteMemo(widget.memoId!);
    _close();
  }

  /// ジャンル選択などと同様、ここでは画面の状態を切り替えるだけで、
  /// 実際のDB反映は _save()(戻る操作でも自動的に呼ばれる)側で行う。
  void _toggleFavorite() {
    setState(() => _isFavorite = !_isFavorite);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final genreProvider = context.watch<GenreProvider>();
    final adsRemoved = context.watch<AppSettingsProvider>().adsRemoved;
    final scheme = Theme.of(context).colorScheme;
    final genre = genreProvider.byId(_selectedGenreId);

    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        // 戻る操作(システムのバックジェスチャー・戻るボタン)でも、
        // 「保存」を押したのと同じように保存する。そうしないと
        // 「保存し忘れて戻ったら内容が消えていた」という事故になりうる。
        _save();
      },
      child: Scaffold(
        appBar: AppBar(
          actions: [
            IconButton(
              icon: Icon(
                _isFavorite ? Icons.star_rounded : Icons.star_border_rounded,
              ),
              color: _isFavorite ? const Color(0xFFF2A900) : null,
              tooltip: _isFavorite ? 'お気に入りを解除' : 'お気に入りに登録',
              onPressed: _toggleFavorite,
            ),
            // 共有・削除は保存ほど頻繁には使わないので、メニューにまとめて
            // 上部に並ぶアイコンを減らす。
            PopupMenuButton<_MemoMenuAction>(
              tooltip: 'その他',
              onSelected: (action) {
                switch (action) {
                  case _MemoMenuAction.share:
                    _shareMemo();
                  case _MemoMenuAction.delete:
                    _delete();
                }
              },
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: _MemoMenuAction.share,
                  child: _MenuRow(icon: Icons.ios_share, label: '共有'),
                ),
                if (widget.memoId != null)
                  const PopupMenuItem(
                    value: _MemoMenuAction.delete,
                    child: _MenuRow(icon: Icons.delete_outline, label: '削除'),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 12),
              child: FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: const Text('保存'),
              ),
            ),
          ],
        ),
        body: GestureDetector(
          // 本文欄などの外側をタップしたらキーボードを閉じる。デフォルトの
          // ままだと、一度入力を始めるとキーボードを下げる手段が
          // (戻る操作くらいしか)無かったため。
          onTap: () => FocusScope.of(context).unfocus(),
          behavior: HitTestBehavior.translucent,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: _GenreSelector(
                            genre: genre,
                            onTap: _chooseGenre,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Spacer(),
                        if (widget.memoId != null)
                          Text(
                            '${formatMemoListDate(_original!.updatedAt)} 更新',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _titleController,
                      textInputAction: TextInputAction.next,
                      onSubmitted: (_) => _contentFocusNode.requestFocus(),
                      decoration: InputDecoration(
                        hintText: 'タイトル',
                        hintStyle: TextStyle(color: scheme.outline),
                        border: InputBorder.none,
                        isDense: true,
                      ),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
              // 本文欄は外側を ListView にせず、ここだけ独立してスクロール
              // させる。文字量が多いメモで、外側のスクロール領域の高さ計算に
              // 本文の再レイアウトが毎回波及しないようにするため。
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: TextField(
                    controller: _contentController,
                    focusNode: _contentFocusNode,
                    decoration: InputDecoration(
                      hintText: '内容を入力…',
                      hintStyle: TextStyle(color: scheme.outline),
                      border: InputBorder.none,
                    ),
                    style: const TextStyle(fontSize: 16, height: 1.7),
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                  ),
                ),
              ),
              SafeArea(
                top: false,
                minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildImagesSection(context),
                    _buildAudioSection(context),
                    _buildAttachmentBar(context),
                  ],
                ),
              ),
            ],
          ),
        ),
        // body の Column ではなく bottomNavigationBar に置く。録音ボタンの
        // すぐ下に固定表示されつつ、Scaffold のレイアウト計算に乗るため、
        // 広告の読み込みタイミングで録音ボタンの位置がずれることもない。
        bottomNavigationBar: adsRemoved ? null : const BannerAdWidget(),
      ),
    );
  }

  /// ジャンルを選ぶシートを開く。以前は全ジャンルのチップを画面上部に
  /// 並べていたが、ジャンルが増えるほど入力欄が下に押しやられるため、
  /// 現在のジャンル1つだけを表示し、変更するときだけ一覧を出す。
  Future<void> _chooseGenre() async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<_GenreChoice>(
      context: context,
      builder: (_) => _GenrePickerSheet(selectedGenreId: _selectedGenreId),
    );
    if (choice == null || !mounted) return;
    if (!choice.createNew) {
      setState(() => _selectedGenreId = choice.genreId);
      return;
    }
    final created = await showGenreEditDialog(context);
    if (created != null && mounted) {
      setState(() => _selectedGenreId = created.id);
    }
  }

  Widget _buildImagesSection(BuildContext context) {
    // 何も付いていないときの「追加を誘う」表示は、音声も含めて統一した
    // 1つの _buildAddAttachmentButton に譲る。ここでは画像・動画が
    // 実際にあるときだけ表示する。
    if (_images.isEmpty && !_isPickingImages) {
      return const SizedBox.shrink();
    }

    // 本文入力中(キーボード表示中)は、写真・動画・音声のカードが
    // 縦に積み上がって入力欄を圧迫してしまう(「メモしづらい」との
    // フィードバックあり)。削除ボタン・追加タイルなど今すぐ使わない
    // 操作を隠し、サムネイルを小さくして高さを抑える。何が添付されて
    // いるか自体は本文入力中も見えたままにしておく(消すと不安になる)。
    final compact = _keyboardVisible;
    final thumbSize = compact ? 44.0 : 80.0;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SizedBox(
        height: thumbSize + 8,
        child: Padding(
          padding: const EdgeInsets.only(top: 8),
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final image in _images)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      GestureDetector(
                        onTap: () => _viewImage(image),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: image.isVideo
                              ? SizedBox(
                                  width: thumbSize,
                                  height: thumbSize,
                                  child: FutureBuilder<String?>(
                                    future: _videoThumbnailFuture(image),
                                    builder: (context, snapshot) {
                                      final thumbPath = snapshot.data;
                                      return Stack(
                                        fit: StackFit.expand,
                                        alignment: Alignment.center,
                                        children: [
                                          Container(color: Colors.black87),
                                          if (thumbPath != null)
                                            Image.file(
                                              File(thumbPath),
                                              fit: BoxFit.cover,
                                            ),
                                          Icon(
                                            Icons.play_circle_outline,
                                            color: Colors.white,
                                            size: compact ? 20 : 32,
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                )
                              : Image.file(
                                  File(image.path),
                                  width: thumbSize,
                                  height: thumbSize,
                                  fit: BoxFit.cover,
                                ),
                        ),
                      ),
                      if (!compact)
                        Positioned(
                          top: -8,
                          right: -8,
                          child: IconButton(
                            icon: const Icon(Icons.cancel),
                            iconSize: 20,
                            color: Colors.black54,
                            onPressed: () => _removeImage(image),
                          ),
                        ),
                    ],
                  ),
                ),
              if (!compact)
                GestureDetector(
                  onTap: _isPickingImages ? null : _pickImagesFromButton,
                  child: Container(
                    width: thumbSize,
                    height: thumbSize,
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: _isPickingImages
                        ? const Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          )
                        : Icon(
                            Icons.add_photo_alternate_outlined,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAudioSection(BuildContext context) {
    // 何も録っていない/ダウンロード中でもないときの「録音を誘う」表示は、
    // 写真・動画も含めて統一した1つの _buildAddAttachmentButton に譲る。
    if (!_isDownloadingModel && _audioPath == null && !_isRecording) {
      return const SizedBox.shrink();
    }
    if (_isDownloadingModel) {
      return Card(
        margin: const EdgeInsets.only(bottom: 10),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              const Text('文字起こしモデルをダウンロード中…'),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _downloadProgress),
              const SizedBox(height: 4),
              Text('${(_downloadProgress * 100).toStringAsFixed(0)}%'),
            ],
          ),
        ),
      );
    }

    // 画像セクションと同様、本文入力中は再生バー・文字起こしボタンなど
    // 今すぐ使わない操作を隠し、再生/一時停止と削除だけの1行に畳む。
    final compact = _keyboardVisible;

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: EdgeInsets.all(compact ? 8 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_audioPath != null) ...[
              Row(
                children: [
                  IconButton(
                    icon: Icon(
                      _isPlaying ? Icons.pause_circle : Icons.play_circle,
                    ),
                    iconSize: compact ? 28 : 36,
                    onPressed: _togglePlayback,
                  ),
                  if (compact)
                    const Expanded(
                      child: Text(
                        '音声メモ',
                        style: TextStyle(fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    )
                  else
                    Expanded(
                      child: _PlaybackSlider(playbackService: _playbackService),
                    ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    iconSize: compact ? 20 : 24,
                    tooltip: '録音を削除',
                    onPressed: _confirmDeleteAudio,
                  ),
                ],
              ),
              if (!compact)
                Align(
                  alignment: Alignment.center,
                  child: TextButton.icon(
                    onPressed: _isTranscribing ? null : _transcribe,
                    icon: _isTranscribing
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.subtitles_outlined),
                    label: Text(_isTranscribing ? '文字起こし中…' : '文字起こしする(オフライン)'),
                  ),
                ),
            ] else if (_isRecording)
              _RecordingControls(
                audioService: _audioService,
                onStop: _toggleRecording,
              ),
          ],
        ),
      ),
    );
  }

  /// キーボードが出ているか。出ている間は画面が狭いので、添付まわりを
  /// 小さく畳む。入力欄のフォーカスではなくキーボードの有無で判定する
  /// (Android では「戻る」でキーボードだけ閉じてもフォーカスは残るため、
  /// フォーカスで判定すると畳んだまま戻らなくなる)。
  bool get _keyboardVisible => MediaQuery.viewInsetsOf(context).bottom > 0;

  /// 「録音」「写真・動画」を直接始められるボタンの列。声ですぐ残せる
  /// ことがこのアプリの持ち味なので、録音は1回のタップで始められる
  /// ようにしている。キーボードが出ている間は画面が狭くなるので隠す。
  Widget _buildAttachmentBar(BuildContext context) {
    if (_keyboardVisible) return const SizedBox.shrink();
    // 録音は1メモにつき1つ。録音済み・録音中・モデルのダウンロード中は
    // 録音ボタンを出さない。
    final canRecord =
        _audioPath == null && !_isRecording && !_isDownloadingModel;
    return Row(
      children: [
        if (canRecord) ...[
          Expanded(
            child: _AttachmentButton(
              icon: Icons.mic_none,
              label: '録音',
              onTap: _toggleRecording,
            ),
          ),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: _AttachmentButton(
            icon: Icons.add_photo_alternate_outlined,
            label: '写真・動画',
            onTap: _isPickingImages ? null : _pickImagesFromButton,
          ),
        ),
      ],
    );
  }
}

enum _MemoMenuAction { share, delete }

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 20, color: Theme.of(context).colorScheme.onSurface),
        const SizedBox(width: 12),
        Text(label),
      ],
    );
  }
}

/// 現在のジャンルを1つだけ表示する小さなボタン。押すと選択シートが開く。
class _GenreSelector extends StatelessWidget {
  const _GenreSelector({required this.genre, required this.onTap});

  final Genre? genre;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.surfaceContainer,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 7, 8, 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (genre != null)
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: genre!.color,
                    shape: BoxShape.circle,
                  ),
                )
              else
                Icon(
                  Icons.label_outline,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  genre?.name ?? '未分類',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                    color: scheme.onSurface,
                  ),
                ),
              ),
              Icon(
                Icons.arrow_drop_down,
                size: 20,
                color: scheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GenreChoice {
  const _GenreChoice.genre(this.genreId) : createNew = false;
  const _GenreChoice.createNew() : genreId = null, createNew = true;

  /// null は「未分類」。
  final String? genreId;
  final bool createNew;
}

class _GenrePickerSheet extends StatelessWidget {
  const _GenrePickerSheet({required this.selectedGenreId});

  final String? selectedGenreId;

  @override
  Widget build(BuildContext context) {
    final genreProvider = context.watch<GenreProvider>();
    final scheme = Theme.of(context).colorScheme;
    // 選択中のジャンルが既に削除されている場合は「未分類」扱いで表示する。
    final effectiveSelectedId = genreProvider.byId(selectedGenreId)?.id;

    Widget option({required String label, Color? color, String? genreId}) {
      final selected = effectiveSelectedId == genreId;
      return ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 24),
        leading: SizedBox(
          width: 24,
          child: Center(
            child: color == null
                ? Icon(Icons.label_outline, size: 20, color: scheme.outline)
                : Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
          ),
        ),
        title: Text(label),
        trailing: selected ? Icon(Icons.check, color: scheme.primary) : null,
        onTap: () => Navigator.of(context).pop(_GenreChoice.genre(genreId)),
      );
    }

    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'ジャンル',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                option(label: '未分類'),
                for (final genre in genreProvider.genres)
                  option(
                    label: genre.name,
                    color: genre.color,
                    genreId: genre.id,
                  ),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: Icon(Icons.add, color: scheme.primary),
                  title: Text(
                    '新しいジャンルを作成',
                    style: TextStyle(color: scheme.primary),
                  ),
                  onTap: () =>
                      Navigator.of(context).pop(const _GenreChoice.createNew()),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AttachmentButton extends StatelessWidget {
  const _AttachmentButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = onTap == null ? scheme.outline : scheme.onSurface;
    return Material(
      color: scheme.surfaceContainer,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: SizedBox(
          height: 46,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 録音中の表示(経過時間・波形)を担う。振幅は約200msごとに更新されるため、
/// [MemoEditScreen] 全体ではなくこのウィジェットだけを再ビルドすることで、
/// 録音中にテキスト入力欄などを含む画面全体が毎回再構築されるのを避ける。
class _RecordingControls extends StatefulWidget {
  const _RecordingControls({required this.audioService, required this.onStop});

  final AudioService audioService;
  final VoidCallback onStop;

  @override
  State<_RecordingControls> createState() => _RecordingControlsState();
}

class _RecordingControlsState extends State<_RecordingControls> {
  Duration _elapsed = Duration.zero;
  List<double> _waveformLevels = [];
  StreamSubscription<Amplitude>? _amplitudeSub;

  @override
  void initState() {
    super.initState();
    _tick();
    _amplitudeSub = widget.audioService.amplitudeStream().listen((amplitude) {
      if (!mounted) return;
      // dBFS(だいたい -50〜0)を 0.0〜1.0 の高さに正規化する。
      final level = ((amplitude.current + 50) / 50).clamp(0.0, 1.0);
      setState(() {
        // RecordingWaveform の CustomPainter は shouldRepaint で levels を
        // 参照比較しているため、既存のリストを in-place で書き換えると
        // 「同じインスタンスのまま」になり変化が検出されず、波形が最初の
        // 1本で止まって見えてしまう。新しいリストを作って差し替える。
        final updated = [..._waveformLevels, level];
        _waveformLevels = updated.length > 80
            ? updated.sublist(updated.length - 80)
            : updated;
      });
    });
  }

  void _tick() {
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      setState(() => _elapsed += const Duration(seconds: 1));
      _tick();
    });
  }

  @override
  void dispose() {
    _amplitudeSub?.cancel();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton.filled(
              icon: const Icon(Icons.stop),
              iconSize: 32,
              style: IconButton.styleFrom(backgroundColor: Colors.red),
              onPressed: widget.onStop,
            ),
            const SizedBox(width: 12),
            Text('録音中… ${_formatDuration(_elapsed)}'),
          ],
        ),
        const SizedBox(height: 8),
        RecordingWaveform(levels: _waveformLevels),
      ],
    );
  }
}

/// 再生位置バー。onPositionChanged は再生中高頻度に発火するため、
/// [MemoEditScreen] 全体ではなくこの小さなウィジェットだけを再ビルドする。
class _PlaybackSlider extends StatefulWidget {
  const _PlaybackSlider({required this.playbackService});

  final PlaybackService playbackService;

  @override
  State<_PlaybackSlider> createState() => _PlaybackSliderState();
}

class _PlaybackSliderState extends State<_PlaybackSlider> {
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration>? _durationSub;

  @override
  void initState() {
    super.initState();
    _positionSub = widget.playbackService.onPositionChanged.listen((pos) {
      if (mounted) setState(() => _position = pos);
    });
    _durationSub = widget.playbackService.onDurationChanged.listen((dur) {
      if (mounted) setState(() => _duration = dur);
    });
  }

  @override
  void dispose() {
    _positionSub?.cancel();
    _durationSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final maxMs = _duration.inMilliseconds == 0 ? 1 : _duration.inMilliseconds;
    return Slider(
      value: _position.inMilliseconds.clamp(0, maxMs).toDouble(),
      max: maxMs.toDouble(),
      onChanged: (v) =>
          widget.playbackService.seek(Duration(milliseconds: v.toInt())),
    );
  }
}

/// 添付動画をフルスクリーンで再生する画面。開くと自動再生し、タップで
/// 再生/一時停止を切り替える。
class _VideoPlayerPage extends StatefulWidget {
  const _VideoPlayerPage(this.path);

  final String path;

  @override
  State<_VideoPlayerPage> createState() => _VideoPlayerPageState();
}

class _VideoPlayerPageState extends State<_VideoPlayerPage> {
  late final VideoPlayerController _controller;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _controller = VideoPlayerController.file(File(widget.path))
      ..initialize().then((_) {
        if (!mounted) return;
        setState(() => _ready = true);
        _controller.play();
      });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _togglePlayback() {
    if (_controller.value.isPlaying) {
      _controller.pause();
    } else {
      _controller.play();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: _ready
            ? GestureDetector(
                onTap: _togglePlayback,
                child: AspectRatio(
                  aspectRatio: _controller.value.aspectRatio,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      VideoPlayer(_controller),
                      AnimatedBuilder(
                        animation: _controller,
                        builder: (context, _) {
                          if (_controller.value.isPlaying) {
                            return const SizedBox.shrink();
                          }
                          return const Icon(
                            Icons.play_circle_outline,
                            color: Colors.white70,
                            size: 72,
                          );
                        },
                      ),
                    ],
                  ),
                ),
              )
            : const CircularProgressIndicator(),
      ),
    );
  }
}

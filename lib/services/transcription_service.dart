import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive_io.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:vosk_flutter/vosk_flutter.dart';

import 'audio_service.dart';

/// オフライン音声認識(Vosk)を利用した文字起こしを提供するサービス。
///
/// 初回のみ日本語モデル(軽量版・約50MB)をダウンロードしてアプリの
/// 保存領域に展開する。以降は完全にオフラインで文字起こしが行える。
///
/// フルサイズ版(vosk-model-ja-0.22、約1GB)も精度は高いが、Vosk公式サイト
/// の説明によると最大16GBのメモリを要し、ハイエンド (i7/Ryzen級) の
/// サーバー・PC向けを想定したものでスマートフォンでの動作は現実的でない
/// ため、あえて軽量版のまま据え置いている。
class TranscriptionService {
  static const String modelName = 'vosk-model-small-ja-0.22';
  static const String modelUrl =
      'https://alphacephei.com/vosk/models/$modelName.zip';

  Model? _model;

  /// モデルのダウンロード進捗(0.0〜1.0)を通知しつつダウンロード・展開する。
  /// すでにダウンロード済みの場合は何もせず即座に完了する。
  Future<void> ensureModelReady({
    void Function(double progress)? onProgress,
  }) async {
    final modelDir = await _modelDirectory();
    if (await modelDir.exists() && !(await modelDir.list().isEmpty)) {
      onProgress?.call(1);
      return;
    }

    // 展開は別名のフォルダに行い、最後まで成功してから本来の名前に
    // 付け替える。本来のフォルダへ直接展開すると、途中でアプリが終了
    // した場合に「中途半端なモデル」が残り、それを準備済みと誤認して
    // 以後ずっと文字起こしに失敗し続ける(再ダウンロードもされない)。
    final extractingDir = Directory('${modelDir.path}.extracting');
    if (await extractingDir.exists()) {
      await extractingDir.delete(recursive: true);
    }
    if (await modelDir.exists()) {
      await modelDir.delete(recursive: true);
    }

    // フルサイズモデルは約1GB。zip全体をメモリ上の List<int> に貯めてから
    // 展開すると、ダウンロード分＋展開時の一時コピー分で端末のメモリを
    // 圧迫し OOM で落ちかねないため、いったんディスクへストリーミング
    // 保存し、zip の展開もファイルから直接ストリーミングで行う。
    final zipFile = await _downloadToTempFile(modelUrl, onProgress);
    final extractingPath = extractingDir.path;
    try {
      await Isolate.run(() {
        final inputStream = InputFileStream(zipFile.path);
        try {
          final archive = ZipDecoder().decodeBuffer(inputStream);
          _extractModelArchive(archive, extractingPath);
        } finally {
          inputStream.close();
        }
      });
    } finally {
      if (await zipFile.exists()) {
        await zipFile.delete();
      }
    }

    // 配布元が zip 内部のトップレベルフォルダ名を変更した場合など、
    // 展開しても想定のパスにモデルが現れないことがある。ここで確定させて
    // おかないと、次に文字起こしを実行した瞬間に分かりにくいエラーになる。
    if (!await extractingDir.exists() || await extractingDir.list().isEmpty) {
      throw StateError('モデルの展開に失敗しました。お手数ですが、もう一度お試しください');
    }
    await extractingDir.rename(modelDir.path);
  }

  /// zip 内のトップレベルフォルダ名がこちらの想定([modelName])と一致しなくても
  /// 文字起こしできるよう、トップレベルの1階層を読み飛ばして常に [destDir] 直下へ
  /// 展開する(Vosk のモデル配布物は通常「<モデル名>/am/...」のように
  /// 単一のルートフォルダを含む)。
  static void _extractModelArchive(Archive archive, String destDir) {
    for (final file in archive.files) {
      final parts = p.split(file.name.replaceAll('\\', '/'));
      if (parts.length <= 1) continue;
      final relativePath = p.joinAll(parts.skip(1));
      if (relativePath.isEmpty) continue;
      final outPath = p.join(destDir, relativePath);
      if (!file.isFile) {
        Directory(outPath).createSync(recursive: true);
        continue;
      }
      final outFile = File(outPath);
      outFile.parent.createSync(recursive: true);
      outFile.writeAsBytesSync(file.content as List<int>);
    }
  }

  Future<bool> isModelReady() async {
    final modelDir = await _modelDirectory();
    return await modelDir.exists() && !(await modelDir.list().isEmpty);
  }

  Future<void> _loadModelIfNeeded() async {
    if (_model != null) return;
    final modelDir = await _modelDirectory();
    if (!await modelDir.exists()) {
      throw StateError('文字起こしモデルがまだダウンロードされていません');
    }
    final vosk = VoskFlutterPlugin.instance();
    try {
      _model = await vosk.createModel(modelDir.path);
    } catch (_) {
      // モデルのファイルが壊れている(以前の版で展開が途中で止まった等)。
      // 残しておくと何度試しても同じ失敗になるので削除し、次回の
      // 文字起こしで改めてダウンロードできるようにする。
      await modelDir.delete(recursive: true);
      throw StateError('文字起こし用のデータが壊れていたため削除しました。もう一度お試しください');
    }
  }

  /// 録音済みの WAV ファイル(16bit PCM, モノラル)からテキストを書き起こす。
  Future<String> transcribeWavFile(String wavPath) async {
    await _loadModelIfNeeded();
    final vosk = VoskFlutterPlugin.instance();
    final recognizer = await vosk.createRecognizer(
      model: _model!,
      sampleRate: kAudioSampleRate,
    );

    try {
      final bytes = await File(wavPath).readAsBytes();
      final pcm = _stripWavHeader(bytes);

      const chunkSize = 8192;
      var pos = 0;
      while (pos + chunkSize < pcm.length) {
        await recognizer.acceptWaveformBytes(
          Uint8List.sublistView(pcm, pos, pos + chunkSize),
        );
        pos += chunkSize;
      }
      if (pos < pcm.length) {
        await recognizer.acceptWaveformBytes(
          Uint8List.sublistView(pcm, pos, pcm.length),
        );
      }

      final resultJson = await recognizer.getFinalResult();
      final decoded = jsonDecode(resultJson) as Map<String, dynamic>;
      final text = (decoded['text'] as String?)?.trim() ?? '';
      // Vosk は認識した単語をスペース区切りで返す(英語などの分かち書き
      // 言語向けの挙動)。日本語は単語間にスペースを入れないため、その
      // ままだと不自然な空白だらけの文になる。ここで取り除いて自然な
      // 文にする。
      return _applyCorrections(text.replaceAll(' ', ''));
    } finally {
      await recognizer.dispose();
    }
  }

  Future<File> _downloadToTempFile(
    String url,
    void Function(double progress)? onProgress,
  ) async {
    final client = http.Client();
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw StateError('ダウンロードできませんでした(サーバーの応答: ${response.statusCode})');
      }
      final total = response.contentLength ?? 0;
      var received = 0;

      final modelsRoot = await _modelsRootDirectory();
      final zipFile = File(p.join(modelsRoot.path, '$modelName.zip.part'));
      final sink = zipFile.openWrite();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            onProgress?.call(received / total);
          }
        }
        await sink.flush();
      } finally {
        await sink.close();
      }
      return zipFile;
    } finally {
      client.close();
    }
  }

  /// 認識結果に対する簡易的な補正。
  ///
  /// vosk-model-small-ja-0.22 は軽量な分、特定の単語を一貫して誤認識する
  /// ことがある。今のところ実際の利用でどの単語がよく誤認識されるかの
  /// データが無いため、ここでは機械的に安全な補正(連続する空白の整理)
  /// のみを行っている。今後、実際に頻出する誤認識パターンが分かったら
  /// [_corrections] にエントリを追加していく。
  static const Map<String, String> _corrections = {};

  String _applyCorrections(String text) {
    var result = text.trim();
    for (final entry in _corrections.entries) {
      result = result.replaceAll(entry.key, entry.value);
    }
    return result;
  }

  Uint8List _stripWavHeader(Uint8List bytes) {
    // 標準的な WAV(RIFF)ファイルの 'data' サブチャンクを探して、
    // そこから先の生の PCM サンプルだけを取り出す。
    final byteData = ByteData.sublistView(bytes);
    var offset = 12; // "RIFF" + size(4) + "WAVE"
    while (offset + 8 <= bytes.length) {
      final chunkId = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final chunkSize = byteData.getUint32(offset + 4, Endian.little);
      final dataStart = offset + 8;
      if (chunkId == 'data') {
        final end = (dataStart + chunkSize) > bytes.length
            ? bytes.length
            : dataStart + chunkSize;
        return Uint8List.sublistView(bytes, dataStart, end);
      }
      offset = dataStart + chunkSize + (chunkSize.isOdd ? 1 : 0);
    }
    // data チャンクが見つからない場合は、そのまま返す(フォールバック)。
    return bytes;
  }

  Future<Directory> _modelsRootDirectory() async {
    final docDir = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docDir.path, 'models'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _modelDirectory() async {
    final root = await _modelsRootDirectory();
    return Directory(p.join(root.path, modelName));
  }

  void dispose() {
    _model?.dispose();
  }
}

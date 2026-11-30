import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';

import 'aliyun_tts.dart';

/// 一段待朗读文本（offsets 相对章节正文）
class TtsSegment {
  final String text;
  final int start;
  final int end;
  const TtsSegment(this.text, this.start, this.end);
}

/// 按句读切分待朗读文本，单段不超过 240 字（阿里云单次约 300 字上限）。
/// 切分时将紧跟标点的右引号/右括号并入本句；纯符号碎片不成段，
/// 避免出现只有 "”" 的句子导致合成失败。
List<TtsSegment> buildTtsSegments(String content) {
  final segments = <TtsSegment>[];
  const splitChars = '。！？…；;\n';
  const closingChars = '”’」』"\'）)】》';

  bool speakable(String s) => s.runes.any((r) =>
      (r >= 0x4E00 && r <= 0x9FFF) ||
      (r >= 0x30 && r <= 0x39) ||
      (r >= 0x41 && r <= 0x5A) ||
      (r >= 0x61 && r <= 0x7A));

  void emit(int from, int to) {
    final text = content.substring(from, to).trim();
    if (text.isNotEmpty && speakable(text)) {
      segments.add(TtsSegment(text, from, to));
    }
  }

  var start = 0;
  var i = 0;
  while (i < content.length) {
    final c = content[i];
    if (splitChars.contains(c) || i + 1 - start >= 240) {
      var end = i + 1;
      while (end < content.length && closingChars.contains(content[end])) {
        end++;
      }
      emit(start, end);
      start = end;
      i = end;
      continue;
    }
    i++;
  }
  emit(start, content.length);
  return segments;
}

/// 音频字节写成临时 mp3 文件，返回路径
Future<String> bytesToTempFile(Uint8List bytes) async {
  final dir = await getTemporaryDirectory();
  final file =
      File('${dir.path}/tts_${DateTime.now().microsecondsSinceEpoch}.mp3');
  await file.writeAsBytes(bytes, flush: true);
  return file.path;
}

/// 双播放器交替 + 3 句预取：不用播放列表，避免动态队列抖动。
/// A 播当前句时，B 已预装下一句，读完立即接力；
/// 后台播放由 audio_session 保持（配合 UIBackgroundModes: audio）。
class TtsController {
  static const _ahead = 3;

  final List<AudioPlayer> _players = [AudioPlayer(), AudioPlayer()];
  int _active = 0;

  AliyunTts? _client;
  List<TtsSegment> _segments = const [];
  int _index = 0;
  bool _playing = false;
  bool _paused = false;
  double _speed = 1.0;

  /// 已合成落盘的句子：段序号 -> 临时文件
  final Map<int, String> _ready = {};
  final Set<int> _inflight = {};
  final Set<String> _tempFiles = {};

  /// 空闲播放器是否已装好下一句
  int? _preparedIndex;
  bool _preparing = false;
  bool _advancing = false;

  Timer? _sleepTimer;
  Duration? _sleepRemaining;

  void Function(int index, int total)? onProgress;
  void Function()? onFinished;
  void Function(String error)? onError;
  void Function(Duration? remaining)? onTimerTick;
  void Function()? onTimerEnd;

  bool get isActive => _playing;
  bool get isPaused => _paused;
  double get speed => _speed;
  Duration? get sleepRemaining => _sleepRemaining;

  TtsController() {
    for (final p in _players) {
      p.playerStateStream.listen((s) {
        if (s.processingState == ProcessingState.completed &&
            identical(p, _players[_active])) {
          _advance();
        }
      });
    }
  }

  Future<void> _initSession() async {
    final session = await AudioSession.instance;
    await session.configure(const AudioSessionConfiguration(
      avAudioSessionCategory: AVAudioSessionCategory.playback,
      avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.duckOthers,
      avAudioSessionMode: AVAudioSessionMode.spokenAudio,
      avAudioSessionRouteSharingPolicy:
          AVAudioSessionRouteSharingPolicy.defaultPolicy,
      avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
      androidAudioAttributes: AndroidAudioAttributes(
        contentType: AndroidAudioContentType.speech,
        usage: AndroidAudioUsage.media,
      ),
      androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
      androidWillPauseWhenDucked: true,
    ));
    await session.setActive(true);
  }

  Future<void> start(AliyunTts client, List<TtsSegment> segments,
      {int fromIndex = 0}) async {
    await stop();
    if (segments.isEmpty) return;
    try {
      await _initSession();
    } catch (_) {}
    _client = client;
    _segments = segments;
    _index = fromIndex.clamp(0, segments.length - 1);
    _playing = true;
    _paused = false;
    _preparedIndex = null;

    // 预置前两句后开播
    await _fillTo(_index + 1);
    if (!_playing) return;
    final ok = await _playAt(_index);
    if (!ok) return;
    _fillTo(_index + _ahead - 1);
  }

  Future<void> _advance() async {
    if (_advancing || !_playing || _paused) return;
    _advancing = true;
    try {
      _index++;
      if (_index >= _segments.length) {
        _playing = false;
        _cleanupTemp();
        onFinished?.call();
        return;
      }
      final ok = await _playAt(_index);
      if (!ok) return;
      _fillTo(_index + _ahead - 1);
    } finally {
      _advancing = false;
    }
  }

  /// 在空闲播放器上播放第 index 句（若已预装则直接接力）。
/// 合成失败的句子自动跳过，不中断整段朗读。
  Future<bool> _playAt(int index) async {
    if (!_playing) return false;
    var i = index;
    while (i < _segments.length && _playing) {
      onProgress?.call(i, _segments.length);
      final usePrepared = _preparedIndex == i;
      final player = _players[1 - _active];
      try {
        if (!usePrepared) {
          final path = await _ensureFile(i);
          if (!_playing) return false;
          await player.setAudioSource(AudioSource.file(path));
        }
        await player.setSpeed(_speed);
        _index = i;
        // 关键：先切换“当前播放器”指针，再开始播放。
        // just_audio 的 play() Future 在播放结束才完成，不能放在指针切换之前 await。
        _active = 1 - _active;
        _preparedIndex = null;
        player.play().catchError((_) {});
        _tryPrepareNext();
        return true;
      } catch (_) {
        // 该句合成失败：跳过继续下一句
        _preparedIndex = null;
        i++;
      }
    }
    if (_playing) {
      _playing = false;
      _cleanupTemp();
      onFinished?.call();
    }
    return false;
  }

  /// 把下一句装进空闲播放器，实现读完即接力
  Future<void> _tryPrepareNext() async {
    if (_preparing || !_playing || _preparedIndex != null) return;
    final next = _index + 1;
    if (next >= _segments.length) return;
    final path = _ready[next];
    if (path == null) return;
    _preparing = true;
    final idle = _players[1 - _active];
    try {
      await idle.setAudioSource(AudioSource.file(path));
      await idle.setSpeed(_speed);
      _preparedIndex = next;
    } catch (_) {
      _preparedIndex = null;
    } finally {
      _preparing = false;
    }
  }

  /// 顺序合成并落盘到 target（含）；单句失败跳过
  Future<void> _fillTo(int target) async {
    if (!_playing || _client == null) return;
    for (var i = _index; i <= target && i < _segments.length; i++) {
      if (!_playing) return;
      if (_ready.containsKey(i) || _inflight.contains(i) || i == _index) {
        continue;
      }
      _inflight.add(i);
      _prefetch(i).then((_) {
        if (_playing) _tryPrepareNext();
      }).catchError((_) {}).whenComplete(() => _inflight.remove(i));
    }
  }

  Future<String> _ensureFile(int index) async {
    final ready = _ready[index];
    if (ready != null) {
      _ready.remove(index);
      return ready;
    }
    final bytes = await _client!.synthesize(_segments[index].text);
    final path = await bytesToTempFile(bytes);
    if (!_playing) {
      _deleteFile(path);
      return path;
    }
    _tempFiles.add(path);
    return path;
  }

  /// 供预取：合成并保存到 _ready
  Future<void> _prefetch(int index) async {
    final bytes = await _client!.synthesize(_segments[index].text);
    if (!_playing) return;
    final path = await bytesToTempFile(bytes);
    if (!_playing) {
      _deleteFile(path);
      return;
    }
    _tempFiles.add(path);
    _ready[index] = path;
  }

  Future<void> setSpeed(double s) async {
    _speed = s.clamp(0.5, 2.0);
    try {
      await _players[_active].setSpeed(_speed);
    } catch (_) {}
  }

  void startSleepTimer(Duration d) {
    _sleepTimer?.cancel();
    _sleepRemaining = d;
    onTimerTick?.call(_sleepRemaining);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final r =
          (_sleepRemaining ?? Duration.zero) - const Duration(seconds: 1);
      if (r <= Duration.zero) {
        _sleepTimer?.cancel();
        _sleepTimer = null;
        _sleepRemaining = null;
        onTimerTick?.call(null);
        stop();
        onTimerEnd?.call();
      } else {
        _sleepRemaining = r;
        onTimerTick?.call(r);
      }
    });
  }

  void cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    _sleepRemaining = null;
    onTimerTick?.call(null);
  }

  Future<void> pause() async {
    if (!_playing) return;
    _paused = true;
    try {
      await _players[_active].pause();
    } catch (_) {}
  }

  Future<void> resume() async {
    if (!_playing) return;
    _paused = false;
    try {
      // 不 await：just_audio 的 play() 在播放结束才完成，等待会卡住调用方
      _players[_active].play().catchError((_) {});
    } catch (_) {}
  }

  void _deleteFile(String path) {
    _tempFiles.remove(path);
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  void _cleanupTemp() {
    for (final p in _tempFiles.toList()) {
      _deleteFile(p);
    }
    _ready.clear();
  }

  Future<void> stop() async {
    _playing = false;
    _paused = false;
    _preparedIndex = null;
    _ready.clear();
    for (final p in _players) {
      try {
        await p.stop();
      } catch (_) {}
    }
    _cleanupTemp();
  }

  Future<void> dispose() async {
    _playing = false;
    _sleepTimer?.cancel();
    await stop();
    for (final p in _players) {
      try {
        await p.dispose();
      } catch (_) {}
    }
  }
}
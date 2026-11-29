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

/// 按句读切分待朗读文本，单段不超过 240 字（阿里云单次约 300 字上限）
List<TtsSegment> buildTtsSegments(String content) {
  final segments = <TtsSegment>[];
  const splitChars = '。！？…；;\n';
  var start = 0;
  var i = 0;
  void flush(int end) {
    if (end <= start) return;
    final text = content.substring(start, end).trim();
    if (text.isNotEmpty) segments.add(TtsSegment(text, start, end));
    start = end;
  }

  while (i < content.length) {
    final c = content[i];
    if (splitChars.contains(c)) {
      flush(i + 1);
    } else if (i + 1 - start >= 240) {
      flush(i + 1);
    }
    i++;
  }
  flush(content.length);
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

/// 顺序合成 + just_audio 队列无缝播放 + 预取 + 后台播放
///
/// 队列管理要点：
/// - _childSegments 显式记录“播放队列位 -> 章节段落序号”的映射，
///   跳段/失败都不会让进度错位；
/// - 开播前先预置 2 段，之后保持领先 3 段；
/// - 队列意外播空（合成过慢）时，用显式 seek(index) 续接而不是依赖自动续播。
class TtsController {
  static const _prefillStart = 2; // 开播前预置段数
  static const _ahead = 3; // 播放领先段数

  final AudioPlayer _player = AudioPlayer();
  ConcatenatingAudioSource? _queue;

  AliyunTts? _client;
  List<TtsSegment> _segments = const [];
  int _fromIndex = 0;
  int _index = 0;
  int _nextToQueue = 0; // 下一个待入队的章节段序号
  int _queuedThrough = -1; // 已入队到的段序号（含跳过）
  final List<int> _childSegments = []; // 队列位 -> 段序号
  bool _active = false;
  bool _paused = false;
  bool _filling = false;
  double _speed = 1.0;

  final Set<String> _tempFiles = {};
  StreamSubscription? _indexSub;
  StreamSubscription? _stateSub;

  Timer? _sleepTimer;
  Duration? _sleepRemaining;

  void Function(int index, int total)? onProgress;
  void Function()? onFinished;
  void Function(String error)? onError;
  void Function(Duration? remaining)? onTimerTick;
  void Function()? onTimerEnd;

  bool get isActive => _active;
  bool get isPaused => _paused;
  double get speed => _speed;
  Duration? get sleepRemaining => _sleepRemaining;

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
    _fromIndex = fromIndex.clamp(0, segments.length - 1);
    _index = _fromIndex;
    _nextToQueue = _fromIndex;
    _queuedThrough = _fromIndex - 1;
    _childSegments.clear();
    _active = true;
    _paused = false;

    final queue = ConcatenatingAudioSource(children: []);
    _queue = queue;
    try {
      await _player.setAudioSource(queue);
    } catch (e) {
      _active = false;
      onError?.call('初始化播放失败：$e');
      return;
    }

    // 先预置前 2 段再开播，避免开播即播空
    await _fillTo(_fromIndex + _prefillStart - 1);
    if (!_active || _childSegments.isEmpty) {
      if (_active) {
        _active = false;
        onError?.call('语音合成失败，无法开始播放');
      }
      return;
    }
    try {
      await _player.setSpeed(_speed);
      await _player.play();
    } catch (e) {
      _active = false;
      onError?.call('播放失败：$e');
      return;
    }
    onProgress?.call(_index, _segments.length);

    _indexSub?.cancel();
    _indexSub = _player.currentIndexStream.listen((qi) {
      if (!_active || qi == null || qi < 0 || qi >= _childSegments.length) {
        return;
      }
      final seg = _childSegments[qi];
      if (seg != _index) {
        _index = seg;
        onProgress?.call(_index, _segments.length);
      }
      _fillTo(_index + _ahead - 1); // 异步补充，内部有防重入
    });
    _stateSub?.cancel();
    _stateSub = _player.processingStateStream.listen((state) {
      if (state == ProcessingState.completed && _active) _onQueueEnd();
    });
    _fillTo(_index + _ahead - 1);
  }

  /// 队列被播空（合成赶不上）：补齐后显式续接
  Future<void> _onQueueEnd() async {
    if (_queuedThrough >= _segments.length - 1) {
      _active = false;
      _cleanupTemp();
      onFinished?.call();
      return;
    }
    // 等当前填充轮结束，然后强制补到下一段
    final sw = Stopwatch()..start();
    while (_filling && sw.elapsed < const Duration(seconds: 5)) {
      await Future.delayed(const Duration(milliseconds: 60));
    }
    await _fillTo(_queuedThrough + 1);
    if (!_active) return;
    final nextQueueIndex = (_player.currentIndex ?? 0) + 1;
    if (nextQueueIndex < _childSegments.length) {
      try {
        await _player.seek(Duration.zero, index: nextQueueIndex);
        await _player.play();
      } catch (e) {
        _active = false;
        onError?.call('播放续接失败：$e');
      }
    } else {
      _active = false;
      onError?.call('语音合成过慢，播放中断，请重试');
    }
  }

  /// 顺序合成并入队直到段序号 target（含）；单段失败跳过但保持映射一致
  Future<void> _fillTo(int target) async {
    if (_filling || !_active || _client == null) return;
    _filling = true;
    try {
      while (_active &&
          _nextToQueue <= target &&
          _nextToQueue < _segments.length) {
        final seg = _nextToQueue;
        try {
          final bytes = await _client!.synthesize(_segments[seg].text);
          if (!_active) return;
          final path = await bytesToTempFile(bytes);
          if (!_active) {
            _tempFiles.remove(path);
            try {
              File(path).deleteSync();
            } catch (_) {}
            return;
          }
          _tempFiles.add(path);
          await _queue!.add(AudioSource.file(path));
          _childSegments.add(seg);
          _queuedThrough = seg;
        } catch (e) {
          _queuedThrough = seg; // 跳过该段
          onError?.call(
              '语音合成失败（已跳过一段）：${e.toString().replaceFirst('Exception: ', '')}');
        }
        _nextToQueue = seg + 1;
      }
    } finally {
      _filling = false;
    }
  }

  Future<void> setSpeed(double s) async {
    _speed = s.clamp(0.5, 2.0);
    try {
      await _player.setSpeed(_speed);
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
    if (!_active) return;
    _paused = true;
    try {
      await _player.pause();
    } catch (_) {}
  }

  Future<void> resume() async {
    if (!_active) return;
    _paused = false;
    try {
      await _player.play();
    } catch (_) {}
  }

  void _cleanupTemp() {
    for (final p in _tempFiles.toList()) {
      try {
        File(p).deleteSync();
      } catch (_) {}
    }
    _tempFiles.clear();
  }

  Future<void> stop() async {
    _active = false;
    _paused = false;
    _indexSub?.cancel();
    _stateSub?.cancel();
    _indexSub = null;
    _stateSub = null;
    try {
      await _player.stop();
    } catch (_) {}
    _queue = null;
    _childSegments.clear();
    _cleanupTemp();
  }

  Future<void> dispose() async {
    _active = false;
    _sleepTimer?.cancel();
    await stop();
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
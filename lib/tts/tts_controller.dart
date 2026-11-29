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

/// 顺序合成 + just_audio 队列无缝播放 + 3 段预取 + 后台播放
class TtsController {
  static const _ahead = 3;

  final AudioPlayer _player = AudioPlayer();
  ConcatenatingAudioSource? _queue;

  AliyunTts? _client;
  List<TtsSegment> _segments = const [];
  int _fromIndex = 0;
  int _index = 0;
  int _queuedThrough = -1; // 已入队到的段落序号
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
    _queuedThrough = _fromIndex - 1;
    _active = true;
    _paused = false;

    final queue = ConcatenatingAudioSource(children: []);
    _queue = queue;
    try {
      await _player.setAudioSource(queue);
    } catch (_) {}

    // 先备好第一段，然后开播
    await _ensureAhead(until: _fromIndex);
    if (!_active) return;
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
      if (!_active || qi == null) return;
      final seg = _fromIndex + qi;
      if (seg != _index) {
        _index = seg;
        onProgress?.call(_index, _segments.length);
        _ensureAhead();
      }
    });
    _stateSub?.cancel();
    _stateSub = _player.processingStateStream.listen((state) {
      if (state != ProcessingState.completed || !_active) return;
      _onQueueEnd();
    });
    _ensureAhead();
  }

  Future<void> _onQueueEnd() async {
    if (_queuedThrough >= _segments.length - 1) {
      _active = false;
      _cleanupTemp();
      onFinished?.call();
      return;
    }
    // 队列暂时断供（合成滞后）：补齐后继续
    await _ensureAhead(until: _queuedThrough + 1);
    if (!_active) return;
    try {
      await _player.seekToNext();
      await _player.play();
    } catch (e) {
      _active = false;
      onError?.call('播放中断：$e');
    }
  }

  /// 顺序合成并入队，保证领先当前朗读位置 _ahead 段
  Future<void> _ensureAhead({int? until}) async {
    if (_filling) return;
    _filling = true;
    try {
      while (_active) {
        final target = until ?? (_index + _ahead - 1);
        if (_queuedThrough >= target ||
            _queuedThrough >= _segments.length - 1) {
          break;
        }
        final next = _queuedThrough + 1;
        try {
          final bytes = await _client!.synthesize(_segments[next].text);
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
          _queuedThrough = next;
        } catch (e) {
          // 单段合成失败：标记跳过，继续下一段
          _queuedThrough = next;
          if (onError != null) {
            onError!('语音合成失败（已跳过一段）：${e.toString().replaceFirst('Exception: ', '')}');
          }
        }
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
    try {
      await _player.stop();
    } catch (_) {}
    _queue = null;
    _cleanupTemp();
  }

  Future<void> dispose() async {
    _active = false;
    _sleepTimer?.cancel();
    _indexSub?.cancel();
    _stateSub?.cancel();
    _cleanupTemp();
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
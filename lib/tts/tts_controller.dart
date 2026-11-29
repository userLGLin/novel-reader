import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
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

/// 把音频字节写成临时 mp3 文件并返回音源（iOS 上 BytesSource 不可靠）
Future<DeviceFileSource> bytesToFileSource(Uint8List bytes) async {
  final dir = await getTemporaryDirectory();
  final file =
      File('${dir.path}/tts_${DateTime.now().microsecondsSinceEpoch}.mp3');
  await file.writeAsBytes(bytes, flush: true);
  return DeviceFileSource(file.path);
}

/// 顺序合成 + 双播放器无缝衔接 + 3 段预取
class TtsController {
  static const _prefetchAhead = 3;

  final List<AudioPlayer> _players = [AudioPlayer(), AudioPlayer()];
  int _activePlayer = 0;

  AliyunTts? _client;
  List<TtsSegment> _segments = const [];
  int _index = 0;
  bool _active = false;
  bool _paused = false;
  double _speed = 1.0;

  /// 已合成并落盘的段落：index -> 临时文件路径
  final Map<int, String> _ready = {};
  final Set<int> _inflight = {};
  final Set<String> _tempFiles = {};

  /// 已装进空闲播放器、等待续播的段落
  int? _preparedIndex;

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

  TtsController() {
    for (final p in _players) {
      p.setAudioContext(AudioContext(
        android: const AudioContextAndroid(
          isSpeakerphoneOn: true,
          audioFocus: AndroidAudioFocus.gain,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: const {},
        ),
      )).catchError((_) {});
      p.onPlayerComplete.listen((_) {
        if (!identical(p, _players[_activePlayer])) return;
        _advance();
      });
    }
  }

  Future<void> _advance() async {
    if (!_active || _paused) return;
    _index++;
    if (_index >= _segments.length) {
      _active = false;
      _cleanupAll();
      onFinished?.call();
      return;
    }
    await _playCurrent();
  }

  Future<void> start(AliyunTts client, List<TtsSegment> segments,
      {int fromIndex = 0}) async {
    await stop();
    _client = client;
    _segments = segments;
    _index = fromIndex.clamp(0, segments.length - 1);
    _active = segments.isNotEmpty;
    _paused = false;
    _ready.clear();
    _inflight.clear();
    _preparedIndex = null;
    _cleanupAll(); // 清理上次会话残留
    if (_active) await _playCurrent();
  }

  Future<void> _playCurrent() async {
    if (!_active || _client == null) return;
    onProgress?.call(_index, _segments.length);
    final player = _players[1 - _activePlayer];
    final prepared = _preparedIndex == _index;
    try {
      final path = await _ensureFile(_index);
      if (!_active) return;
      if (!prepared) {
        await player.setSource(DeviceFileSource(path));
      }
      await player.setPlaybackRate(_speed);
      await player.resume();
      _activePlayer = 1 - _activePlayer;
      _preparedIndex = null;
      _ready.remove(_index);
    } catch (e) {
      _active = false;
      _cleanupAll();
      onError?.call(e.toString().replaceFirst('Exception: ', ''));
      return;
    }
    _prefetchMore();
    _tryPrepareNext();
  }

  /// 预取后 3 段（合成即落盘）
  void _prefetchMore() {
    for (var k = 1; k <= _prefetchAhead; k++) {
      final i = _index + k;
      if (i >= _segments.length) break;
      if (_ready.containsKey(i) || _inflight.contains(i)) continue;
      _inflight.add(i);
      _ensureFile(i).then((path) {
        if (!_active) {
          _deleteFile(path);
          return;
        }
        _ready[i] = path;
        _tryPrepareNext();
      }).catchError((_) {}).whenComplete(() => _inflight.remove(i));
    }
  }

  /// 把下一段装进空闲播放器，做到读完即续播
  bool _preparing = false;
  Future<void> _tryPrepareNext() async {
    if (_preparing || !_active || _preparedIndex != null) return;
    final next = _index + 1;
    if (next >= _segments.length) return;
    final path = _ready[next];
    if (path == null) return;
    final idle = _players[1 - _activePlayer];
    _preparing = true;
    try {
      await idle.setSource(DeviceFileSource(path));
      await idle.setPlaybackRate(_speed);
      _preparedIndex = next;
    } catch (_) {
      _preparedIndex = null;
    } finally {
      _preparing = false;
    }
  }

  Future<String> _ensureFile(int index) async {
    final ready = _ready[index];
    if (ready != null) {
      _ready.remove(index);
      return ready;
    }
    final bytes = await _client!.synthesize(_segments[index].text);
    final dir = await getTemporaryDirectory();
    final path =
        '${dir.path}/tts_${DateTime.now().microsecondsSinceEpoch}_$index.mp3';
    await File(path).writeAsBytes(bytes, flush: true);
    _tempFiles.add(path);
    return path;
  }

  void _deleteFile(String? path) {
    if (path == null) return;
    _tempFiles.remove(path);
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  void _cleanupAll() {
    for (final p in _tempFiles.toList()) {
      _deleteFile(p);
    }
    _ready.clear();
  }

  /// 播放速率（实时生效，区间 0.5–2.0）
  Future<void> setSpeed(double s) async {
    _speed = s.clamp(0.5, 2.0);
    try {
      await _players[_activePlayer].setPlaybackRate(_speed);
    } catch (_) {}
  }

  /// 定时停止：到点自动停止朗读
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
    await _players[_activePlayer].pause();
  }

  Future<void> resume() async {
    if (!_active) return;
    _paused = false;
    await _players[_activePlayer].resume();
  }

  Future<void> stop() async {
    _active = false;
    _paused = false;
    _preparedIndex = null;
    _ready.clear();
    for (final p in _players) {
      try {
        await p.stop();
      } catch (_) {}
    }
    _cleanupAll();
  }

  Future<void> dispose() async {
    _active = false;
    _sleepTimer?.cancel();
    _cleanupAll();
    for (final p in _players) {
      try {
        await p.dispose();
      } catch (_) {}
    }
  }
}
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:path_provider/path_provider.dart';

import 'aliyun_tts.dart';

/// 把音频字节写成临时 mp3 文件并返回音源（iOS 上 BytesSource 不可靠）
Future<DeviceFileSource> bytesToFileSource(Uint8List bytes) async {
  final dir = await getTemporaryDirectory();
  final file =
      File('${dir.path}/tts_${DateTime.now().microsecondsSinceEpoch}.mp3');
  await file.writeAsBytes(bytes, flush: true);
  return DeviceFileSource(file.path);
}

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

/// 顺序合成 + 播放 + 预取下一段
class TtsController {
  final AudioPlayer _player = AudioPlayer();
  AliyunTts? _client;
  List<TtsSegment> _segments = const [];
  int _index = 0;
  bool _active = false;
  bool _paused = false;
  String? _lastTempPath;
  double _speed = 1.0;
  Timer? _sleepTimer;
  Duration? _sleepRemaining;
  final Map<int, Uint8List> _prefetch = {};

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
    _player.setAudioContext(AudioContext(
      android: const AudioContextAndroid(
        isSpeakerphoneOn: true,
        audioFocus: AndroidAudioFocus.gain,
      ),
      iOS: AudioContextIOS(
        category: AVAudioSessionCategory.playback,
        options: const {},
      ),
    )).catchError((_) {});
    _player.onPlayerComplete.listen((_) async {
      if (!_active || _paused) return;
      _index++;
      if (_index >= _segments.length) {
        _active = false;
        onFinished?.call();
        return;
      }
      await _playCurrent();
    });
  }

  Future<void> start(AliyunTts client, List<TtsSegment> segments,
      {int fromIndex = 0}) async {
    await stop();
    _client = client;
    _segments = segments;
    _index = fromIndex.clamp(0, segments.length - 1);
    _active = segments.isNotEmpty;
    _paused = false;
    _prefetch.clear();
    if (_active) await _playCurrent();
  }

  Future<void> _playCurrent() async {
    if (!_active || _client == null) return;
    final seg = _segments[_index];
    onProgress?.call(_index, _segments.length);
    Uint8List bytes;
    try {
      bytes = _prefetch.remove(_index) ?? await _client!.synthesize(seg.text);
    } catch (e) {
      _active = false;
      onError?.call(e.toString().replaceFirst('Exception: ', ''));
      return;
    }
    if (!_active) return;
    _doPrefetch(_index + 1);
    try {
      await _player.stop();
      final source = await bytesToFileSource(bytes);
      if (!_active) {
        _deleteTemp(source.path);
        return;
      }
      await _player.play(source);
      try {
        await _player.setPlaybackRate(_speed);
      } catch (_) {}
      final old = _lastTempPath;
      _lastTempPath = source.path;
      if (old != null) _deleteTemp(old);
    } catch (e) {
      _active = false;
      onError?.call('播放失败：$e');
    }
  }

  void _doPrefetch(int i) {
    if (_client == null || i >= _segments.length || _prefetch.containsKey(i)) {
      return;
    }
    _client!.synthesize(_segments[i].text).then((b) {
      if (_active) _prefetch[i] = b;
    }).catchError((_) {});
  }

  /// 播放速率（实时生效，区间 0.5–2.0）
  Future<void> setSpeed(double s) async {
    _speed = s.clamp(0.5, 2.0);
    try {
      await _player.setPlaybackRate(_speed);
    } catch (_) {}
  }

  /// 定时停止：到点自动停止朗读
  void startSleepTimer(Duration d) {
    _sleepTimer?.cancel();
    _sleepRemaining = d;
    onTimerTick?.call(_sleepRemaining);
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final r = (_sleepRemaining ?? Duration.zero) - const Duration(seconds: 1);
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
    await _player.pause();
  }

  Future<void> resume() async {
    if (!_active) return;
    _paused = false;
    await _player.resume();
  }

  void _deleteTemp(String path) {
    try {
      File(path).deleteSync();
    } catch (_) {}
  }

  Future<void> stop() async {
    _active = false;
    _paused = false;
    _prefetch.clear();
    try {
      await _player.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    _active = false;
    _sleepTimer?.cancel();
    final path = _lastTempPath;
    if (path != null) _deleteTemp(path);
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
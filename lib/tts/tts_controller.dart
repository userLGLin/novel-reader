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
/// 切分时将紧跟标点的右引号/右括号并入本句；纯符号碎片不成段。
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

/// 单播放器顺序朗读：只有一个状态机，一个"正在播放"的事实来源。
/// 句间可能有一次很短的加载间隙，换取结构上的确定性（不会出现双声/跳段）。
/// 后台播放由 audio_session 保持（配合 UIBackgroundModes: audio）。
class TtsController {
  static const _ahead = 3;

  final AudioPlayer _player = AudioPlayer();
  StreamSubscription? _stateSub;

  AliyunTts? _client;
  List<TtsSegment> _segments = const [];
  int _index = 0;
  bool _playing = false;
  bool _paused = false;
  bool _advancing = false;
  double _speed = 1.0;
  int _session = 0; // 每次 start/stop 自增，用于作废旧异步流程

  final Map<int, String> _ready = {};
  final Set<int> _inflight = {};
  final Set<String> _tempFiles = {};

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
    final sid = ++_session;
    _client = client;
    _segments = segments;
    _index = fromIndex.clamp(0, segments.length - 1);
    _playing = true;
    _paused = false;

    _stateSub = _player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        _advance(sid);
      }
    });
    await _playAt(sid, _index);
  }

  Future<void> _advance(int sid) async {
    if (sid != _session || !_playing || _paused || _advancing) return;
    _advancing = true;
    try {
      await _playAt(sid, _index + 1);
    } finally {
      _advancing = false;
    }
  }

  /// 播放第 i 段（合成失败自动跳过）。sid 不匹配说明会话已作废。
  Future<void> _playAt(int sid, int i) async {
    while (i < _segments.length) {
      if (sid != _session || !_playing) return;
      onProgress?.call(i, _segments.length);
      try {
        var path = _ready.remove(i);
        if (path == null) {
          final bytes = await _client!.synthesize(_segments[i].text);
          if (sid != _session || !_playing) return;
          path = await bytesToTempFile(bytes);
          if (sid != _session || !_playing) {
            _deleteFile(path);
            return;
          }
          _tempFiles.add(path);
        }
        await _player.setAudioSource(AudioSource.file(path));
        if (sid != _session || !_playing) return;
        await _player.setSpeed(_speed);
        _index = i;
        _player.play().catchError((_) {});
        _fillAhead(sid);
        return;
      } catch (_) {
        i++; // 该段合成失败，跳过
      }
    }
    if (sid == _session && _playing) {
      _playing = false;
      _cleanupTemp();
      onFinished?.call();
    }
  }

  void _fillAhead(int sid) {
    for (var k = 1; k <= _ahead; k++) {
      final i = _index + k;
      if (i >= _segments.length || _ready.containsKey(i)) continue;
      if (_inflight.contains(i)) continue;
      _inflight.add(i);
      _client!
          .synthesize(_segments[i].text)
          .then((bytes) async {
            if (sid != _session || !_playing) return;
            final path = await bytesToTempFile(bytes);
            if (sid != _session || !_playing) {
              _deleteFile(path);
              return;
            }
            _tempFiles.add(path);
            _ready[i] = path;
          })
          .catchError((_) {})
          .whenComplete(() => _inflight.remove(i));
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
    if (!_playing) return;
    _paused = true;
    try {
      await _player.pause();
    } catch (_) {}
  }

  Future<void> resume() async {
    if (!_playing) return;
    _paused = false;
    try {
      _player.play().catchError((_) {});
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
    _session++;
    _playing = false;
    _paused = false;
    await _stateSub?.cancel();
    _stateSub = null;
    _ready.clear();
    try {
      await _player.stop();
    } catch (_) {}
    _cleanupTemp();
  }

  Future<void> dispose() async {
    _playing = false;
    _sleepTimer?.cancel();
    await stop();
    try {
      await _player.dispose();
    } catch (_) {}
  }
}
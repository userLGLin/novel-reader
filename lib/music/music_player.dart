import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'music_api.dart';
import 'music_models.dart';

class MusicPlayState {
  final List<MusicTrack> queue;
  final int index;
  final bool playing;
  final bool loading;
  const MusicPlayState({
    this.queue = const [],
    this.index = -1,
    this.playing = false,
    this.loading = false,
  });

  MusicTrack? get track =>
      (index >= 0 && index < queue.length) ? queue[index] : null;
}

/// 全局音乐播放器（歌单队列顺序播放，支持后台/锁屏）
class MusicPlayerController {
  MusicPlayerController._();
  static final MusicPlayerController instance = MusicPlayerController._();

  final AudioPlayer _player = AudioPlayer();
  final ValueNotifier<MusicPlayState> state =
      ValueNotifier(const MusicPlayState());

  AudioPlayer get audio => _player;

  bool _inited = false;
  int _playSession = 0;

  Future<void> _init() async {
    if (_inited) return;
    _inited = true;
    try {
      final s = await AudioSession.instance;
      await s.configure(const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playback,
        avAudioSessionCategoryOptions: AVAudioSessionCategoryOptions.duckOthers,
        avAudioSessionMode: AVAudioSessionMode.defaultMode,
        avAudioSessionRouteSharingPolicy:
            AVAudioSessionRouteSharingPolicy.defaultPolicy,
        avAudioSessionSetActiveOptions: AVAudioSessionSetActiveOptions.none,
        androidAudioAttributes: AndroidAudioAttributes(
          contentType: AndroidAudioContentType.music,
          usage: AndroidAudioUsage.media,
        ),
        androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
        androidWillPauseWhenDucked: true,
      ));
      await s.setActive(true);
    } catch (_) {}
    _player.currentIndexStream.listen((_) => _sync());
    _player.playerStateStream.listen((_) => _sync());
    _player.processingStateStream.listen((ps) {
      if (ps == ProcessingState.completed) _sync();
    });
  }

  void _sync() {
    final cur = state.value;
    if (cur.queue.isEmpty) return;
    final idx = _player.currentIndex ?? cur.index;
    final ps = _player.processingState;
    final playing = _player.playing && ps != ProcessingState.completed;
    final loading =
        ps == ProcessingState.loading || ps == ProcessingState.buffering;
    state.value = MusicPlayState(
      queue: cur.queue,
      index: idx.clamp(0, cur.queue.length - 1),
      playing: playing,
      loading: loading,
    );
  }

  /// 以 tracks 为播放队列，从 index 开始顺序播放
  Future<void> playQueue(List<MusicTrack> tracks, int index) async {
    if (tracks.isEmpty) return;
    await _init();
    final start = index.clamp(0, tracks.length - 1);
    final sid = ++_playSession;
    state.value = MusicPlayState(
        queue: List.of(tracks), index: start, playing: false, loading: true);
    // 解析真实播放地址（酷我需要实时换取直链，其余音源直接可用）
    final urls = await _resolveAll(tracks);
    if (sid != _playSession) return;
    final playable = <MusicTrack>[];
    final resolved = <String>[];
    final map = <int, int>{};
    for (var i = 0; i < tracks.length; i++) {
      final u = urls[i];
      if (u == null) continue;
      map[i] = playable.length;
      playable.add(tracks[i]);
      resolved.add(u);
    }
    if (playable.isEmpty) {
      state.value = MusicPlayState(
          queue: List.of(tracks), index: start, playing: false, loading: false);
      return;
    }
    int newStart;
    final mapped = map[start];
    if (mapped != null) {
      newStart = mapped;
    } else {
      // 选中的那首解析失败：优先顺延到后面最近的可播曲目，否则回退到前面的
      final after = map.keys.where((k) => k > start).toList()..sort();
      final before = map.keys.where((k) => k < start).toList()..sort();
      newStart = after.isNotEmpty ? map[after.first]! : map[before.last]!;
    }
    state.value = MusicPlayState(
        queue: playable, index: newStart, playing: false, loading: true);
    try {
      final src = ConcatenatingAudioSource(children: [
        for (var i = 0; i < playable.length; i++)
          AudioSource.uri(Uri.parse(resolved[i]), tag: playable[i].id),
      ]);
      await _player.setAudioSource(src,
          initialIndex: newStart, initialPosition: Duration.zero);
      if (sid != _playSession) return;
      _player.play().catchError((_) {});
    } catch (_) {
      if (sid != _playSession) return;
      state.value = MusicPlayState(
          queue: playable, index: newStart, playing: false, loading: false);
    }
    _sync();
  }

  /// 并发解析播放地址（最多 8 个并发），失败的返回 null
  static Future<List<String?>> _resolveAll(List<MusicTrack> tracks) async {
    final out = List<String?>.filled(tracks.length, null);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next;
        if (i >= tracks.length) return;
        next++;
        try {
          out[i] = await MusicApi.resolvePlayUrl(tracks[i]);
        } catch (_) {
          out[i] = null;
        }
      }
    }

    await Future.wait([
      for (var k = 0; k < 8 && k < tracks.length; k++) worker(),
    ]);
    return out;
  }

  Future<void> toggle() async {
    if (state.value.track == null) return;
    if (_player.playing) {
      await _player.pause();
    } else {
      if (_player.processingState == ProcessingState.completed) {
        try {
          await _player.seek(Duration.zero,
              index: state.value.index.clamp(0, state.value.queue.length - 1));
        } catch (_) {}
      }
      _player.play().catchError((_) {});
    }
    _sync();
  }

  Future<void> next() async {
    if (state.value.index + 1 >= state.value.queue.length) return;
    try {
      await _player.seekToNext();
      _player.play().catchError((_) {});
    } catch (_) {}
    _sync();
  }

  Future<void> previous() async {
    if (state.value.index <= 0) return;
    try {
      await _player.seekToPrevious();
      _player.play().catchError((_) {});
    } catch (_) {}
    _sync();
  }

  Future<void> seek(Duration pos) async {
    try {
      await _player.seek(pos);
    } catch (_) {}
  }

  /// 直接跳播当前队列的第 index 首
  Future<void> playAt(int index) async {
    if (index < 0 || index >= state.value.queue.length) return;
    try {
      await _player.seek(Duration.zero, index: index);
      _player.play().catchError((_) {});
    } catch (_) {}
    _sync();
  }

  Future<void> stop() async {
    try {
      await _player.stop();
    } catch (_) {}
    final cur = state.value;
    state.value = MusicPlayState(
        queue: cur.queue, index: cur.index, playing: false, loading: false);
  }

  /// 从歌单移除后调用：若移除的是当前曲目则停止
  Future<void> onTrackRemoved(String id) async {
    final cur = state.value;
    final playingId = cur.track?.id;
    if (playingId == id) {
      await stop();
    }
  }
}
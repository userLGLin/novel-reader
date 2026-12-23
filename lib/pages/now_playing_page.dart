import 'package:flutter/cupertino.dart';

import '../music/music_models.dart';
import '../music/music_player.dart';

/// 全屏播放器详情页（苹果音乐风格）
class NowPlayingPage extends StatelessWidget {
  const NowPlayingPage({super.key});

  String _fmt(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final player = MusicPlayerController.instance;
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      child: SafeArea(
        child: ValueListenableBuilder<MusicPlayState>(
          valueListenable: player.state,
          builder: (context, st, __) {
            final t = st.track;
            if (t == null) {
              return Center(
                child: CupertinoButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('返回'),
                ),
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: Row(
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(40, 40),
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Icon(CupertinoIcons.chevron_down,
                            size: 24, color: Color(0xFF000000)),
                      ),
                      const Expanded(
                        child: Center(
                          child: Text(
                            '正在播放',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF8E8E93),
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 40),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                    children: [
                      _artwork(t, context),
                      const SizedBox(height: 26),
                      Text(
                        t.title,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF000000),
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        t.artist,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 15,
                          color: Color(0xFF8E8E93),
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _progress(player),
                      const SizedBox(height: 8),
                      _controls(player, st),
                      const SizedBox(height: 26),
                      const Text(
                        '播放队列',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF8E8E93),
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFFFF),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < st.queue.length; i++) ...[
                              if (i > 0)
                                const Padding(
                                  padding: EdgeInsets.only(left: 52),
                                  child: SizedBox(
                                    height: 0.5,
                                    child:
                                        ColoredBox(color: Color(0xFFE5E5EA)),
                                  ),
                                ),
                              _queueRow(player, st, i),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _artwork(MusicTrack t, BuildContext context) {
    final w = MediaQuery.of(context).size.width;
    final size = (w - 88).clamp(160.0, 330.0);
    Widget child = t.artworkUrl.isEmpty
        ? Container(
            width: size,
            height: size,
            color: const Color(0xFFE5E5EA),
            child: const Icon(CupertinoIcons.music_note_2,
                size: 64, color: Color(0xFF8E8E93)),
          )
        : Image.network(
            t.artworkUrl,
            width: size,
            height: size,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => Container(
              width: size,
              height: size,
              color: const Color(0xFFE5E5EA),
              child: const Icon(CupertinoIcons.music_note_2,
                  size: 64, color: Color(0xFF8E8E93)),
            ),
          );
    return Center(
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(16),
          boxShadow: const [
            BoxShadow(
              color: Color(0x38000000),
              blurRadius: 26,
              offset: Offset(0, 12),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: child,
        ),
      ),
    );
  }

  Widget _progress(MusicPlayerController player) {
    return StreamBuilder<Duration>(
      stream: player.audio.positionStream,
      builder: (context, posSnap) {
        return StreamBuilder<Duration?>(
          stream: player.audio.durationStream,
          builder: (context, durSnap) {
            final dur = durSnap.data ?? Duration.zero;
            final pos = posSnap.data ?? Duration.zero;
            final maxMs = dur.inMilliseconds <= 0 ? 1.0 : dur.inMilliseconds.toDouble();
            final v = pos.inMilliseconds.toDouble().clamp(0.0, maxMs);
            return Column(
              children: [
                CupertinoSlider(
                  value: v,
                  min: 0,
                  max: maxMs,
                  onChanged: (x) => player.seek(Duration(milliseconds: x.round())),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(_fmt(pos),
                          style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF8E8E93),
                              decoration: TextDecoration.none)),
                      Text(_fmt(dur),
                          style: const TextStyle(
                              fontSize: 11,
                              color: Color(0xFF8E8E93),
                              decoration: TextDecoration.none)),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _controls(MusicPlayerController player, MusicPlayState st) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: player.previous,
          child: const Icon(CupertinoIcons.backward_end,
              size: 30, color: Color(0xFF000000)),
        ),
        const SizedBox(width: 34),
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: player.toggle,
          child: st.loading
              ? const CupertinoActivityIndicator(radius: 18)
              : Icon(
                  st.playing
                      ? CupertinoIcons.pause_circle_fill
                      : CupertinoIcons.play_circle_fill,
                  size: 64,
                  color: const Color(0xFF000000),
                ),
        ),
        const SizedBox(width: 34),
        CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: player.next,
          child: const Icon(CupertinoIcons.forward_end,
              size: 30, color: Color(0xFF000000)),
        ),
      ],
    );
  }

  Widget _queueRow(MusicPlayerController player, MusicPlayState st, int i) {
    final t = st.queue[i];
    final current = i == st.index;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => player.playAt(i),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Row(
          children: [
            Icon(
              current
                  ? (st.playing
                      ? CupertinoIcons.speaker_3_fill
                      : CupertinoIcons.speaker_2)
                  : CupertinoIcons.music_note,
              size: 16,
              color: current ? const Color(0xFF007AFF) : const Color(0xFFC7C7CC),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight:
                          current ? FontWeight.w600 : FontWeight.w400,
                      color: current
                          ? const Color(0xFF007AFF)
                          : const Color(0xFF000000),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  Text(
                    t.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Color(0xFF8E8E93),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
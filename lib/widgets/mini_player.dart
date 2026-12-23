import 'package:flutter/cupertino.dart';

import '../music/music_player.dart';
import '../pages/now_playing_page.dart';

/// 全局常驻迷你播放条（显示在所有 Tab 之上），点击进入全屏播放器
class MiniPlayerBar extends StatelessWidget {
  const MiniPlayerBar({super.key});

  @override
  Widget build(BuildContext context) {
    final player = MusicPlayerController.instance;
    return ValueListenableBuilder<MusicPlayState>(
      valueListenable: player.state,
      builder: (context, st, __) {
        final t = st.track;
        if (t == null) return const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.of(context).push(
            CupertinoPageRoute(
              fullscreenDialog: true,
              builder: (_) => const NowPlayingPage(),
            ),
          ),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xF7FFFFFF),
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x26000000),
                  blurRadius: 12,
                  offset: Offset(0, 4),
                ),
              ],
            ),
            child: Row(
              children: [
                _artwork(t.artworkUrl, 40),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF000000),
                          decoration: TextDecoration.none,
                        ),
                      ),
                      const SizedBox(height: 1),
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
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(40, 40),
                  onPressed: player.toggle,
                  child: st.loading
                      ? const CupertinoActivityIndicator(radius: 9)
                      : Icon(
                          st.playing
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_fill,
                          size: 26,
                          color: const Color(0xFF000000),
                        ),
                ),
                CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(40, 40),
                  onPressed: player.next,
                  child: const Icon(CupertinoIcons.forward_end,
                      size: 22, color: Color(0xFF000000)),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _artwork(String url, double size) {
    if (url.isEmpty) {
      return Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: const Color(0xFFE5E5EA),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(CupertinoIcons.music_note,
            size: 20, color: Color(0xFF8E8E93)),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(
        url,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: size,
          height: size,
          color: const Color(0xFFE5E5EA),
          child: const Icon(CupertinoIcons.music_note,
              size: 20, color: Color(0xFF8E8E93)),
        ),
      ),
    );
  }
}
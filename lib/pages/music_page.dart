import 'package:flutter/cupertino.dart';

import '../music/music_models.dart';
import '../music/music_player.dart';
import '../store.dart';
import 'music_search_page.dart';

/// 音乐 Tab：歌单 + 迷你播放器
class MusicPage extends StatefulWidget {
  const MusicPage({super.key});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  final _store = Store.instance;
  final _player = MusicPlayerController.instance;

  void _playFrom(int i) {
    _player.playQueue(List.of(_store.musicPlaylist), i);
  }

  Future<void> _showTrackActions(MusicTrack t) async {
    await showCupertinoModalPopup<void>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: Text(t.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _playFrom(_store.musicPlaylist.indexWhere((x) => x.id == t.id));
            },
            child: const Text('播放'),
          ),
          CupertinoActionSheetAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(ctx);
              await _store.removeFromPlaylist(t.id);
              await _player.onTrackRemoved(t.id);
            },
            child: const Text('从歌单移除'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      child: Stack(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: _store.musicRevision,
            builder: (context, _, __) {
              final list = _store.musicPlaylist;
              return CustomScrollView(
                slivers: [
                  const CupertinoSliverNavigationBar(
                    largeTitle: Text('音乐'),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                              builder: (_) => const MusicSearchPage()),
                        ),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE3E3E8),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(CupertinoIcons.search,
                                  size: 18, color: Color(0xFF8E8E93)),
                              SizedBox(width: 6),
                              Text(
                                '搜索歌曲、歌手',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF8E8E93),
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (list.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.music_note_2,
                                size: 52, color: Color(0xFFC7C7CC)),
                            SizedBox(height: 12),
                            Text(
                              '歌单还是空的',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF8E8E93),
                                decoration: TextDecoration.none,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              '点上方搜索框搜歌，加入歌单后在这里播放',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFFAEAEB2),
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else ...[
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 2, 20, 8),
                        child: Text(
                          '歌单 · ${list.length} 首',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF8E8E93),
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: ValueListenableBuilder<MusicPlayState>(
                        valueListenable: _player.state,
                        builder: (context, st, __) {
                          return Container(
                            margin: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFFFFFF),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (var i = 0; i < list.length; i++) ...[
                                  if (i > 0)
                                    const Padding(
                                      padding: EdgeInsets.only(left: 68),
                                      child: SizedBox(
                                        height: 0.5,
                                        child: ColoredBox(
                                            color: Color(0xFFE5E5EA)),
                                      ),
                                    ),
                                  _trackRow(
                                      list[i],
                                      i,
                                      st.track?.id == list[i].id,
                                      st.playing && st.track?.id == list[i].id),
                                ],
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ],
              );
            },
          ),
          Positioned(
            left: 12,
            right: 12,
            bottom: 10,
            child: ValueListenableBuilder<MusicPlayState>(
              valueListenable: _player.state,
              builder: (context, st, __) {
                if (st.track == null) return const SizedBox.shrink();
                return _miniPlayer(st);
              },
            ),
          ),
        ],
      ),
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

  Widget _trackRow(MusicTrack t, int index, bool isCurrent, bool isPlaying) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _playFrom(index),
      onLongPress: () => _showTrackActions(t),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            _artwork(t.artworkUrl, 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: isCurrent
                          ? const Color(0xFF007AFF)
                          : const Color(0xFF000000),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    t.artist,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF8E8E93),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
            if (isCurrent)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: Icon(
                  isPlaying
                      ? CupertinoIcons.speaker_3_fill
                      : CupertinoIcons.speaker_2,
                  size: 16,
                  color: const Color(0xFF007AFF),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _miniPlayer(MusicPlayState st) {
    final t = st.track!;
    return Container(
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
            onPressed: _player.toggle,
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
            onPressed: _player.next,
            child: const Icon(CupertinoIcons.forward_end,
                size: 22, color: Color(0xFF000000)),
          ),
        ],
      ),
    );
  }
}
import 'package:flutter/cupertino.dart';

import '../import_action.dart';
import '../music/music_api.dart';
import '../music/music_models.dart';
import '../music/music_player.dart';
import '../store.dart';

/// 音乐搜索页（多音源聚合：酷我 / 网易云 / Audius / iTunes 试听）
class MusicSearchPage extends StatefulWidget {
  const MusicSearchPage({super.key});

  @override
  State<MusicSearchPage> createState() => _MusicSearchPageState();
}

class _MusicSearchPageState extends State<MusicSearchPage> {
  final _kw = TextEditingController();
  final _store = Store.instance;
  final _player = MusicPlayerController.instance;
  List<MusicTrack>? _results;
  bool _searching = false;

  @override
  void dispose() {
    _kw.dispose();
    super.dispose();
  }

  Future<void> _search(String kwRaw) async {
    final kw = kwRaw.trim();
    if (kw.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _results = null;
    });
    try {
      final list = await MusicApi.search(kw);
      if (!mounted) return;
      setState(() => _results = list);
      if (list.isEmpty) showToast(context, '没有找到相关音乐');
    } catch (e) {
      if (mounted) showToast(context, '搜索失败：$e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _add(MusicTrack t) async {
    final added = await _store.addToPlaylist(t);
    if (!mounted) return;
    showToast(context, added ? '已加入歌单' : '已在歌单中');
    setState(() {});
  }

  String _fmtDuration(int ms) {
    final s = (ms / 1000).round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  Widget _artwork(String url) {
    if (url.isEmpty) {
      return Container(
        width: 44,
        height: 44,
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
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => Container(
          width: 44,
          height: 44,
          color: const Color(0xFFE5E5EA),
          child: const Icon(CupertinoIcons.music_note,
              size: 20, color: Color(0xFF8E8E93)),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      navigationBar: const CupertinoNavigationBar(
        middle: Text('搜索音乐'),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            CupertinoSearchTextField(
              controller: _kw,
              placeholder: '搜索歌曲或歌手',
              onSubmitted: _search,
            ),
            const SizedBox(height: 6),
            const Text(
              '酷我 / 网易云 / Audius 完整曲目 · iTunes 30 秒试听兜底',
              style: TextStyle(
                fontSize: 11,
                color: Color(0xFF8E8E93),
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 12),
            _buildBody(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_searching) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: CupertinoActivityIndicator(radius: 14)),
      );
    }
    final results = _results;
    if (results == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Column(
          children: [
            Icon(CupertinoIcons.music_note_2,
                size: 46, color: Color(0xFFC7C7CC)),
            SizedBox(height: 10),
            Text(
              '搜索想听的歌，点 ＋ 加入歌单',
              style: TextStyle(
                fontSize: 14,
                color: Color(0xFF8E8E93),
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      );
    }
    if (results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(
          child: Text(
            '没有结果',
            style: TextStyle(
              color: Color(0xFF8E8E93),
              decoration: TextDecoration.none,
            ),
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < results.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(left: 68),
                child: SizedBox(
                  height: 0.5,
                  child: ColoredBox(color: Color(0xFFE5E5EA)),
                ),
              ),
            _resultRow(results[i]),
          ],
        ],
      ),
    );
  }

  Widget _resultRow(MusicTrack t) {
    final added = _store.inPlaylist(t.id);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        // 点某首时把同音源的结果作为播放队列，避免把其他源的重复歌一起塞进队列
        final all = _results ?? const <MusicTrack>[];
        final same = all.where((x) => x.source == t.source).toList();
        final i = same.indexWhere((x) => x.id == t.id);
        _player.playQueue(same, i < 0 ? 0 : i);
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            _artwork(t.artworkUrl),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    t.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF000000),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE5E5EA),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          t.sourceLabel,
                          style: const TextStyle(
                            fontSize: 10,
                            height: 1.2,
                            color: Color(0xFF636366),
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          '${t.artist}  ·  ${_fmtDuration(t.durationMs)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF8E8E93),
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(38, 38),
              onPressed: added ? null : () => _add(t),
              child: Icon(
                added
                    ? CupertinoIcons.check_mark_circled_solid
                    : CupertinoIcons.plus_circle,
                size: 26,
                color: added
                    ? const Color(0xFF34C759)
                    : const Color(0xFF007AFF),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
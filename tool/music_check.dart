import 'package:novel_reader/music/music_api.dart';

/// 音乐链路验证：多音源聚合搜索 -> 打印各源结果与可播放地址
Future<void> main(List<String> args) async {
  final kw = args.isNotEmpty ? args[0] : '周杰伦';
  final list = await MusicApi.search(kw);
  final bySource = <String, int>{};
  for (final t in list) {
    bySource[t.sourceLabel] = (bySource[t.sourceLabel] ?? 0) + 1;
  }
  print('搜索 "$kw": 共 ${list.length} 首 -> $bySource');
  final seen = <String>{};
  for (final t in list) {
    if (!seen.add(t.source)) continue;
    print('  [${t.sourceLabel}] ${t.title} / ${t.artist} / ${t.durationMs}ms');
    print('    art: ${t.artworkUrl.isEmpty ? '(none)' : t.artworkUrl}');
    try {
      final u = await MusicApi.resolvePlayUrl(t);
      print('    play: ${u.length > 100 ? u.substring(0, 100) : u}');
    } catch (e) {
      print('    play: 解析失败 $e');
    }
  }
}

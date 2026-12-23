import 'package:novel_reader/music/music_api.dart';

/// 音乐链路验证：搜索 -> 打印结果与试听地址
Future<void> main(List<String> args) async {
  final kw = args.isNotEmpty ? args[0] : '周杰伦';
  final list = await MusicApi.search(kw);
  print('搜索 "$kw": ${list.length} 首');
  for (final t in list.take(4)) {
    print('  - ${t.title} / ${t.artist} / ${t.durationMs}ms');
    print('    art: ${t.artworkUrl.isEmpty ? '(none)' : t.artworkUrl.substring(0, 60)}');
    print('    preview: ${t.previewUrl.substring(0, 70)}');
  }
}
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'music_models.dart';

/// iTunes Search API（免费、无需 key、30 秒正规试听）
class MusicApi {
  static Future<List<MusicTrack>> search(String keyword) async {
    final url = Uri.parse(
        'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(keyword)}&media=music&entity=song&limit=30');
    final resp = await http.get(url).timeout(const Duration(seconds: 20));
    if (resp.statusCode != 200) {
      throw Exception('HTTP ${resp.statusCode}');
    }
    final j = jsonDecode(utf8.decode(resp.bodyBytes));
    final list = <MusicTrack>[];
    for (final r in (j['results'] as List? ?? const [])) {
      if (r is! Map) continue;
      final preview = r['previewUrl'] as String? ?? '';
      if (preview.isEmpty) continue;
      var art = r['artworkUrl100'] as String? ?? '';
      if (art.isEmpty) art = r['artworkUrl60'] as String? ?? '';
      art = art.replaceAll('100x100bb', '300x300bb');
      list.add(MusicTrack(
        id: '${r['trackId'] ?? preview.hashCode}',
        title: (r['trackName'] as String? ?? '').trim(),
        artist: (r['artistName'] as String? ?? '').trim(),
        artworkUrl: art,
        previewUrl: preview,
        durationMs: (r['trackTimeMillis'] as num?)?.toInt() ?? 0,
      ));
    }
    return list;
  }
}
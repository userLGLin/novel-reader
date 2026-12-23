import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'music_models.dart';

/// HTML 实体清理（酷我接口里会出现 &nbsp; 之类）
String decodeHtmlEntities(String s) {
  if (!s.contains('&')) return s;
  return s
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll(RegExp(r'[ \t]{2,}'), ' ')
      .trim();
}

/// 多音源聚合音乐搜索：
/// - 酷我：完整歌曲（播放前用 anti.s 实时换取直链）
/// - 网易云：仅免费曲目（VIP / 付费专辑过滤掉），走 outer/url 直链
/// - Audius：国外独立音乐人上传的完整曲目（无需 key）
/// - iTunes：官方 30 秒试听（兜底）
class MusicApi {
  static const _appName = 'Orion';
  static const _ua =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1';

  static final _cjk = RegExp(r'[\u4e00-\u9fff]');

  /// 聚合搜索：各音源并发请求，任一失败不影响其他源
  static Future<List<MusicTrack>> search(String keyword) async {
    final kw = keyword.trim();
    if (kw.isEmpty) return const [];
    final parts = await Future.wait([
      _guard(() => _searchKuwo(kw)),
      _guard(() => _searchNetease(kw)),
      // Audius 曲库以欧美为主，中文关键词全是版权冒传（播放会被节点黑名单拦截），直接跳过
      if (_cjk.hasMatch(kw))
        Future.value(const <MusicTrack>[])
      else
        _guard(() => _searchAudius(kw)),
      _guard(() => _searchItunes(kw)),
    ]);
    return [for (final p in parts) ...p];
  }

  static Future<List<MusicTrack>> _guard(
      Future<List<MusicTrack>> Function() f) async {
    try {
      return await f().timeout(const Duration(seconds: 15));
    } catch (_) {
      return const <MusicTrack>[];
    }
  }

  /// 播放前解析真实音频地址（酷我直链会过期，需要实时换取）
  static Future<String> resolvePlayUrl(MusicTrack t) async {
    if (t.needsResolve) {
      final url = Uri.parse(
          'https://antiserver.kuwo.cn/anti.s?type=convert_url&format=mp3&response=url&rid=MUSIC_${t.sourceId}');
      final resp = await http
          .get(url, headers: {'User-Agent': _ua})
          .timeout(const Duration(seconds: 10));
      final u = resp.body.trim();
      if (u.startsWith('http')) return u.replaceFirst('http://', 'https://');
      throw Exception('酷我解析失败');
    }
    if (t.previewUrl.isEmpty) throw Exception('无可用播放地址');
    return t.previewUrl;
  }

  // ---------------------------------------------------------------------------
  // 酷我
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _searchKuwo(String kw) async {
    final url = Uri.parse('https://search.kuwo.cn/r.s?all=${Uri.encodeQueryComponent(kw)}'
        '&ft=music&itemset=web_2013&client=kt&pn=0&rn=20&rformat=json&encoding=utf8');
    final resp = await http
        .get(url, headers: {'User-Agent': _ua})
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return const [];
    final items = parseKuwoAbslist(utf8.decode(resp.bodyBytes, allowMalformed: true));
    final list = <MusicTrack>[];
    final seen = <String>{};
    for (final it in items) {
      if (it['online'] == '0') continue;
      final rid = RegExp(r'\d+').firstMatch(it['dc_targetid'] ?? it['musicrid'] ?? '')?.group(0);
      if (rid == null || rid.isEmpty || !seen.add(rid)) continue;
      var title = decodeHtmlEntities(it['songname'] ?? '');
      if (title.isEmpty) title = decodeHtmlEntities(it['name'] ?? '');
      if (title.isEmpty) continue;
      final artist = decodeHtmlEntities(it['artist'] ?? '');
      final dur = int.tryParse(it['duration'] ?? '') ?? 0;
      list.add(MusicTrack(
        id: 'kuwo:$rid',
        title: title,
        artist: artist,
        artworkUrl: '',
        previewUrl: '',
        durationMs: dur * 1000,
        source: 'kuwo',
        sourceId: rid,
      ));
    }
    if (list.isEmpty) return list;
    // 并发补封面（仅前 20 首）
    final arts = await _mapLimited<String, String>(
        list.map((t) => t.sourceId).toList(), 6, _kuwoPic);
    final out = <MusicTrack>[];
    for (var i = 0; i < list.length; i++) {
      out.add(arts[i].isEmpty ? list[i] : list[i].copyWith(artworkUrl: arts[i]));
    }
    return out;
  }

  /// 酷我封面接口返回的是图片 URL 文本
  static Future<String> _kuwoPic(String rid) async {
    try {
      final resp = await http.get(
          Uri.parse(
              'https://artistpicserver.kuwo.cn/pic.web?corp=kuwo&type=rid_pic&pictype=500&size=500&rid=$rid'),
          headers: {'User-Agent': _ua}).timeout(const Duration(seconds: 6));
      final s = resp.body.trim();
      if (s.startsWith('http')) return s.replaceFirst('http://', 'https://');
    } catch (_) {}
    return '';
  }

  /// 解析酷我搜索接口 r.s 返回的类 Python 字典文本（'abslist':[{...},{...}]）
  static List<Map<String, String>> parseKuwoAbslist(String body) {
    final out = <Map<String, String>>[];
    final start = body.indexOf("'abslist'");
    if (start < 0) return out;
    var i = body.indexOf('[', start);
    if (i < 0) return out;
    i++;
    while (i < body.length) {
      final c = body[i];
      if (c == ' ' || c == ',' || c == '\n' || c == '\r' || c == '\t') {
        i++;
        continue;
      }
      if (c != '{') break;
      final begin = i;
      var depth = 0;
      var inStr = false;
      var quote = '';
      var esc = false;
      for (; i < body.length; i++) {
        final ch = body[i];
        if (inStr) {
          if (esc) {
            esc = false;
          } else if (ch == '\\') {
            esc = true;
          } else if (ch == quote) {
            inStr = false;
          }
        } else {
          if (ch == "'" || ch == '"') {
            inStr = true;
            quote = ch;
          } else if (ch == '{') {
            depth++;
          } else if (ch == '}') {
            depth--;
            if (depth == 0) {
              i++;
              break;
            }
          }
        }
      }
      final flat = _parsePyDictFlat(body.substring(begin, i));
      // 键统一转小写（酷我原始键名是大写，如 SONGNAME / DC_TARGETID）
      out.add({for (final e in flat.entries) e.key.toLowerCase(): e.value});
    }
    return out;
  }

  /// 只解析字典第一层的键值（字符串 / 标量），跳过嵌套结构
  static Map<String, String> _parsePyDictFlat(String block) {
    final m = <String, String>{};
    final n = block.length - 1; // 去掉末尾 '}'
    var i = 1; // 跳过开头 '{'
    while (i < n) {
      while (i < n &&
          (block[i] == ',' ||
              block[i] == ' ' ||
              block[i] == '\n' ||
              block[i] == '\r' ||
              block[i] == '\t')) {
        i++;
      }
      if (i >= n) break;
      if (block[i] != "'" && block[i] != '"') break;
      final q = block[i];
      final ks = ++i;
      while (i < n && block[i] != q) {
        if (block[i] == '\\') i++;
        i++;
      }
      final key = block.substring(ks, i);
      i++; // 收尾引号
      while (i < n && block[i] != ':') {
        i++;
      }
      i++; // 冒号
      while (i < n && (block[i] == ' ' || block[i] == '\t')) {
        i++;
      }
      if (i >= n) break;
      final c = block[i];
      if (c == q) {
        i++;
        final sb = StringBuffer();
        while (i < n) {
          final ch = block[i];
          if (ch == '\\' && i + 1 < n) {
            sb.write(block[i + 1]);
            i += 2;
            continue;
          }
          if (ch == q) {
            i++;
            break;
          }
          sb.write(ch);
          i++;
        }
        m[key] = sb.toString();
      } else if (c == '{' || c == '[') {
        final open = c;
        final close = c == '{' ? '}' : ']';
        var depth = 0;
        var inS = false;
        var pq = '';
        var esc = false;
        while (i < n) {
          final ch = block[i];
          if (inS) {
            if (esc) {
              esc = false;
            } else if (ch == '\\') {
              esc = true;
            } else if (ch == pq) {
              inS = false;
            }
          } else {
            if (ch == "'" || ch == '"') {
              inS = true;
              pq = ch;
            } else if (ch == open) {
              depth++;
            } else if (ch == close) {
              depth--;
              if (depth == 0) {
                i++;
                break;
              }
            }
          }
          i++;
        }
      } else {
        final vs = i;
        while (i < n && block[i] != ',') {
          i++;
        }
        m[key] = block.substring(vs, i).trim();
      }
    }
    return m;
  }

  // ---------------------------------------------------------------------------
  // 网易云（仅免费曲目）
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _searchNetease(String kw) async {
    final url = Uri.parse(
        'https://music.163.com/api/search/get/web?s=${Uri.encodeQueryComponent(kw)}&type=1&limit=30&offset=0');
    final resp = await http.get(url, headers: {
      'User-Agent': _ua,
      'Referer': 'https://music.163.com/',
    }).timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return const [];
    final j = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
    final songs = ((j['result'] as Map?)?['songs'] as List?) ?? const [];
    final list = <MusicTrack>[];
    final ids = <int>[];
    for (final s in songs) {
      if (s is! Map) continue;
      final fee = (s['fee'] as num?)?.toInt() ?? 0;
      // fee: 0 免费 / 8 低音质免费 / 1 VIP / 4 付费专辑
      if (fee == 1 || fee == 4) continue;
      final id = (s['id'] as num?)?.toInt();
      if (id == null) continue;
      final title = '${s['name'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      final artist = ((s['artists'] as List?) ?? const [])
          .whereType<Map>()
          .map((a) => '${a['name'] ?? ''}')
          .where((x) => x.isNotEmpty)
          .join('/');
      list.add(MusicTrack(
        id: 'netease:$id',
        title: title,
        artist: artist,
        artworkUrl: '',
        previewUrl: 'https://music.163.com/song/media/outer/url?id=$id.mp3',
        durationMs: (s['duration'] as num?)?.toInt() ?? 0,
        source: 'netease',
        sourceId: '$id',
      ));
      ids.add(id);
    }
    if (ids.isEmpty) return list;
    // 批量补封面
    try {
      final idsParam = Uri.encodeQueryComponent(jsonEncode(ids));
      final r = await http.get(
          Uri.parse('https://music.163.com/api/song/detail?ids=$idsParam'),
          headers: {
            'User-Agent': _ua,
            'Referer': 'https://music.163.com/',
          }).timeout(const Duration(seconds: 8));
      if (r.statusCode == 200) {
        final d = jsonDecode(utf8.decode(r.bodyBytes, allowMalformed: true));
        final pics = <int, String>{};
        for (final s in ((d['songs'] as List?) ?? const [])) {
          if (s is! Map) continue;
          final pic = (s['album'] as Map?)?['picUrl'] as String? ?? '';
          final id = (s['id'] as num?)?.toInt();
          if (id != null && pic.isNotEmpty) pics[id] = pic;
        }
        if (pics.isNotEmpty) {
          for (var i = 0; i < list.length; i++) {
            final pic = pics[int.tryParse(list[i].sourceId)];
            if (pic != null) list[i] = list[i].copyWith(artworkUrl: pic);
          }
        }
      }
    } catch (_) {}
    return list;
  }

  // ---------------------------------------------------------------------------
  // Audius（合法完整曲目）
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _searchAudius(String kw) async {
    final url = Uri.parse(
        'https://api.audius.co/v1/tracks/search?query=${Uri.encodeQueryComponent(kw)}&app_name=$_appName&limit=10');
    final resp = await http
        .get(url, headers: {'User-Agent': _ua})
        .timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return const [];
    final j = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
    final list = <MusicTrack>[];
    for (final t in ((j['data'] as List?) ?? const [])) {
      if (t is! Map) continue;
      if (t['is_streamable'] == false || t['is_delete'] == true) continue;
      final id = '${t['id'] ?? ''}';
      if (id.isEmpty) continue;
      final title = '${t['title'] ?? ''}'.trim();
      if (title.isEmpty) continue;
      final art = t['artwork'] as Map?;
      final artUrl = '${art?['480x480'] ?? art?['150x150'] ?? ''}';
      final user = '${(t['user'] as Map?)?['name'] ?? ''}'.trim();
      list.add(MusicTrack(
        id: 'audius:$id',
        title: title,
        artist: user,
        artworkUrl: artUrl.startsWith('http') ? artUrl : '',
        previewUrl:
            'https://api.audius.co/v1/tracks/$id/stream?app_name=$_appName',
        durationMs: ((t['duration'] as num?)?.toInt() ?? 0) * 1000,
        source: 'audius',
        sourceId: id,
      ));
    }
    return list;
  }

  // ---------------------------------------------------------------------------
  // iTunes（30 秒试听，兜底）
  // ---------------------------------------------------------------------------

  static Future<List<MusicTrack>> _searchItunes(String kw) async {
    final url = Uri.parse(
        'https://itunes.apple.com/search?term=${Uri.encodeQueryComponent(kw)}&media=music&entity=song&limit=15');
    // 注意：iTunes 对浏览器 UA 会 301 到 musics:// 私有协议，必须用默认 UA
    final resp = await http.get(url).timeout(const Duration(seconds: 12));
    if (resp.statusCode != 200) return const [];
    final j = jsonDecode(utf8.decode(resp.bodyBytes, allowMalformed: true));
    final list = <MusicTrack>[];
    for (final r in (j['results'] as List? ?? const [])) {
      if (r is! Map) continue;
      final preview = r['previewUrl'] as String? ?? '';
      if (preview.isEmpty) continue;
      var art = r['artworkUrl100'] as String? ?? '';
      if (art.isEmpty) art = r['artworkUrl60'] as String? ?? '';
      art = art.replaceAll('100x100bb', '300x300bb');
      final tid = '${r['trackId'] ?? preview.hashCode}';
      list.add(MusicTrack(
        id: 'itunes:$tid',
        title: (r['trackName'] as String? ?? '').trim(),
        artist: (r['artistName'] as String? ?? '').trim(),
        artworkUrl: art,
        previewUrl: preview,
        durationMs: (r['trackTimeMillis'] as num?)?.toInt() ?? 0,
        source: 'itunes',
        sourceId: tid,
      ));
    }
    return list;
  }

  // ---------------------------------------------------------------------------

  /// 带并发上限的 map
  static Future<List<R>> _mapLimited<T, R>(
      List<T> items, int limit, Future<R> Function(T) fn) async {
    final out = List<R?>.filled(items.length, null);
    var next = 0;
    Future<void> worker() async {
      while (true) {
        final i = next;
        if (i >= items.length) return;
        next++;
        out[i] = await fn(items[i]);
      }
    }

    await Future.wait([
      for (var k = 0; k < limit && k < items.length; k++) worker(),
    ]);
    return out.cast<R>();
  }
}

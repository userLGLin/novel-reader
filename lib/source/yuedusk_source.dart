import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'source_base.dart';

export 'source_base.dart';

/// yuedusk 书源适配器：
/// 搜索（.c_row）→ 详情（og:novel 元信息）→ 目录（ul.chapters）→ 正文（#clickeye_content）
/// 注意：该站要求浏览器风格请求头，缺 Accept/Accept-Language 会被直接重置连接。
class BookSourceAdapter implements SourceAdapter {
  @override
  String get id => 'yuedusk';

  @override
  bool get supportsSearch => true;

  /// 站点换域名时只需要改这里
  static const baseUrl = 'http://www.yeudusk.com';

  static const _ua =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
      'Mobile/15E148 Safari/604.1';

  static Map<String, String> get _headers => {
        'User-Agent': _ua,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh-Hans;q=0.9',
      };

  Future<dom.Document> _get(String url) async {
    Object? lastError;
    for (var attempt = 0; attempt < 3; attempt++) {
      try {
        final resp = await http
            .get(Uri.parse(url), headers: _headers)
            .timeout(const Duration(seconds: 20));
        if (resp.statusCode == 200) {
          return html_parser.parse(
              utf8.decode(resp.bodyBytes, allowMalformed: true));
        }
        lastError = 'HTTP ${resp.statusCode}';
      } catch (e) {
        lastError = e;
      }
      await Future.delayed(Duration(milliseconds: 400 * (attempt + 1)));
    }
    throw Exception('请求失败：$lastError');
  }

  String _abs(String url, String base) {
    if (url.startsWith('http')) return url;
    return Uri.parse(base).resolve(url).toString();
  }

  /// 搜索：返回搜索结果列表
  @override
  Future<List<SourceBookItem>> search(String keyword) async {
    final doc = await _get(
        '$baseUrl/modules/article/search.php?q=${Uri.encodeQueryComponent(keyword)}');
    final results = <SourceBookItem>[];
    for (final row in doc.querySelectorAll('.c_row')) {
      final a = row.querySelector('.c_subject a');
      if (a == null) continue;
      final href = a.attributes['href'] ?? '';
      final m = RegExp(r'/book/(\d+)/?').firstMatch(href);
      if (m == null) continue;
      var author = '';
      var kind = '';
      var latest = '';
      final tagBlocks = row.querySelectorAll('.c_tag');
      if (tagBlocks.isNotEmpty) {
        final spans = tagBlocks.first.querySelectorAll('span');
        for (var i = 0; i + 1 < spans.length; i += 2) {
          final label = spans[i].text.trim();
          final value = spans[i + 1].text.trim();
          if (label.startsWith('作者')) {
            author = value;
          } else if (label.startsWith('类别')) {
            kind = value;
          }
        }
      }
      if (tagBlocks.length > 1) {
        final la = tagBlocks.last.querySelector('a');
        if (la != null) latest = la.text.trim();
      }
      final title = a.text.trim();
      if (title.isEmpty) continue;
      results.add(SourceBookItem(
        bookId: m.group(1)!,
        title: title,
        author: author,
        kind: kind,
        latestChapter: latest,
      ));
    }
    return results;
  }

  /// 取目录页地址（og:novel:read_url，缺失时找 /html/ 后缀的链接）
  @override
  Future<String> tocUrl(String bookId) async {
    final doc = await _get('$baseUrl/book/$bookId/');
    final meta = doc.querySelector('meta[property="og:novel:read_url"]');
    final content = meta?.attributes['content']?.trim();
    if (content != null && content.isNotEmpty) return content;
    for (final a in doc.querySelectorAll('a')) {
      final href = a.attributes['href'] ?? '';
      if (RegExp(r'/html/\d+/\d+/?$').hasMatch(href)) {
        return _abs(href, '$baseUrl/book/$bookId/');
      }
    }
    throw Exception('未找到目录地址');
  }

  /// 取书籍标题与作者（详情页元信息）
  @override
  Future<(String, String)> bookInfo(String bookId) async {
    final doc = await _get('$baseUrl/book/$bookId/');
    final t = doc
            .querySelector('meta[property="og:novel:book_name"]')
            ?.attributes['content']
            ?.trim() ??
        '';
    final a = doc
            .querySelector('meta[property="og:novel:author"]')
            ?.attributes['content']
            ?.trim() ??
        '';
    return (t, a);
  }

  /// 章节列表（去重、保序）
  @override
  Future<List<SourceChapter>> chapters(String toc) async {
    final doc = await _get(toc);
    var links = doc.querySelectorAll('ul.chapters li a');
    if (links.isEmpty) links = doc.querySelectorAll('.chapters li a');
    final seen = <String>{};
    final out = <SourceChapter>[];
    for (final a in links) {
      final href = a.attributes['href'];
      if (href == null || href.isEmpty) continue;
      final url = _abs(href, toc);
      if (!seen.add(url)) continue;
      out.add(SourceChapter(a.text.trim(), url));
    }
    return out;
  }

  /// 抓一章正文：去掉 HTML、<br> 转换行、清站名水印；该站标题沿用目录标题
  @override
  Future<(String, String)> fetchChapter(String url) async {
    final doc = await _get(url);
    final node = doc.querySelector('#clickeye_content');
    if (node == null) throw Exception('未找到正文节点');
    var html = node.innerHtml
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    var text = html_parser.parseFragment(html).text ?? '';
    // 水印与广告行清理
    text = text
        .replaceAll(RegExp(r'[（(]\s*阅读库[^)）\n]*[)）]'), '')
        .replaceAll(RegExp(r'阅读库\s*推荐各位书友阅读[：:][^\n]*'), '')
        .replaceAll(RegExp(r'(阅读库|yeudusk)\s*www\.yeudusk\.com'), '');
    final lines = text
        .split('\n')
        .map((l) => l.replaceAll('\u00A0', ' ').trim())
        .where((l) => l.isNotEmpty)
        .toList();
    return ('', lines.join('\n'));
  }

  /// 章节 URL 对比：挑出本地还没有的新章节（保序）
  static List<SourceChapter> freshChapters(
      List<SourceChapter> all, Set<String> knownUrls) {
    return [
      for (final c in all)
        if (!knownUrls.contains(c.url)) c
    ];
  }
}
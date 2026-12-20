import 'dart:convert';

import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import 'package:http/http.dart' as http;

import 'source_base.dart';

export 'source_base.dart';

/// 看客书斋（kankeshuzhai.com）适配器
/// - 无站内搜索：通过"粘贴书链接/书 ID"添加
/// - 详情页 /book/{aid}.html：h1=书名，/author/xxx.html=作者，最新章节给出最大章号 N
/// - 章节 URL 纯数字规律：/book/{aid}-{n}.html（n=1..N），章名从章节页 h1 回填
/// - 部分章节内容跨多页：/book/{aid}-{n}-2.html…，沿"下一页"链接拼接
class KankeshuzhaiAdapter implements SourceAdapter {
  static const baseUrl = 'https://www.kankeshuzhai.com';

  @override
  String get id => 'kankeshuzhai';

  @override
  bool get supportsSearch => false;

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

  /// 从链接或裸 ID 里解析书 ID：
  /// https://www.kankeshuzhai.com/book/JCCEAI-1.html -> JCCEAI
  /// https://www.kankeshuzhai.com/chapter/JCCEAI.html -> JCCEAI
  /// JCCEAI -> JCCEAI
  static String? parseBookId(String input) {
    final s = input.trim();
    final m = RegExp(r'kankeshuzhai\.com/(?:book|chapter)/([A-Za-z0-9]+)')
        .firstMatch(s);
    if (m != null) return m.group(1);
    if (RegExp(r'^[A-Za-z0-9]{4,12}$').hasMatch(s)) return s;
    return null;
  }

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

  @override
  Future<List<SourceBookItem>> search(String keyword) async => const [];

  @override
  Future<String> tocUrl(String bookId) async => '$baseUrl/book/$bookId.html';

  @override
  Future<(String, String)> bookInfo(String bookId) async {
    final doc = await _get('$baseUrl/book/$bookId.html');
    final title = doc.querySelector('h1')?.text.trim() ?? '';
    var author = '';
    for (final a in doc.querySelectorAll('a')) {
      final href = a.attributes['href'] ?? '';
      final m = RegExp(r'/author/([^/]+?)\.html').firstMatch(href);
      if (m != null) {
        try {
          author = Uri.decodeComponent(m.group(1)!);
        } catch (_) {
          author = m.group(1)!;
        }
        break;
      }
    }
    return (title, author);
  }

  /// 目录：从详情页"最新章节"链接里取最大章号 N，按规律生成 1..N
  @override
  Future<List<SourceChapter>> chapters(String toc) async {
    final doc = await _get(toc);
    final m = RegExp(r'/book/([A-Za-z0-9]+)\.html').firstMatch(toc);
    final aid = m?.group(1) ?? '';
    if (aid.isEmpty) throw Exception('无法识别书 ID');
    var maxChapter = 0;
    final re = RegExp('/book/' + RegExp.escape(aid) + r'-(\d+)\.html');
    for (final a in doc.querySelectorAll('a')) {
      final href = a.attributes['href'] ?? '';
      final mm = re.firstMatch(href);
      if (mm != null) {
        final n = int.tryParse(mm.group(1)!) ?? 0;
        if (n > maxChapter) maxChapter = n;
      }
    }
    if (maxChapter <= 0) throw Exception('未识别到章节');
    return [
      for (var n = 1; n <= maxChapter; n++)
        SourceChapter('第 $n 章', '$baseUrl/book/$aid-$n.html')
    ];
  }

  @override
  Future<(String, String)> fetchChapter(String url) async {
    final base = RegExp(r'/book/([A-Za-z0-9]+)-(\d+)(?:-(\d+))?\.html')
        .firstMatch(url);
    if (base == null) throw Exception('无法识别章节地址');
    final aid = base.group(1)!;
    final chap = base.group(2)!;

    var title = '';
    final paragraphs = <String>[];
    var current = url;
    for (var round = 0; round < 30; round++) {
      final doc = await _get(current);
      if (title.isEmpty) {
        title = doc.querySelector('h1')?.text.trim() ?? '';
      }
      final node = doc.querySelector('.content');
      if (node != null) {
        final ps = node.querySelectorAll('p');
        if (ps.isNotEmpty) {
          for (final p in ps) {
            final t = p.text.trim();
            if (t.isNotEmpty) paragraphs.add(t);
          }
        } else {
          final html = node.innerHtml
              .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
          var text = html_parser.parseFragment(html).text ?? '';
          text = text.replaceAll('\u00A0', ' ');
          for (final line in text.split('\n')) {
            final t = line.trim();
            if (t.isNotEmpty) paragraphs.add(t);
          }
        }
      }
      // 找"下一页"；若仍指向本章后续分页则继续
      String? nextUrl;
      for (final a in doc.querySelectorAll('a')) {
        if (a.text.trim() == '下一页') {
          final href = a.attributes['href'] ?? '';
          if (href.startsWith('/')) {
            nextUrl = '$baseUrl$href';
          } else if (href.startsWith('http')) {
            nextUrl = href;
          }
          break;
        }
      }
      if (nextUrl != null &&
          RegExp('/book/$aid-$chap-\\d+\\.html').hasMatch(nextUrl)) {
        current = nextUrl;
        continue;
      }
      break;
    }
    // 清理广告/水印行
    final cleaned = paragraphs
        .map((l) => l.replaceAll('\u00A0', ' ').trim())
        .where((l) =>
            l.isNotEmpty &&
            !l.contains('看客书斋') &&
            !l.contains('点击下一页') &&
            !l.contains('请收藏') &&
            !l.contains('最新网址') &&
            !RegExp(r'^https?://').hasMatch(l))
        .toList();
    return (title, cleaned.join('\n'));
  }
}

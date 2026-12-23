import 'dart:convert';
import 'dart:typed_data';

import 'package:fast_gbk/fast_gbk.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:novel_reader/models.dart';
import 'package:novel_reader/music/music_api.dart';
import 'package:novel_reader/music/music_models.dart';
import 'package:novel_reader/pagination.dart';
import 'package:novel_reader/tts/tts_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decodeTxt', () {
    test('UTF-8 正常解码', () {
      final bytes = Uint8List.fromList(utf8.encode('第一章 起点\n正文内容'));
      expect(decodeTxt(bytes), '第一章 起点\n　　正文内容');
    });

    test('UTF-8 BOM 被去掉', () {
      final bytes =
          Uint8List.fromList([0xEF, 0xBB, 0xBF, ...utf8.encode('你好')]);
      expect(decodeTxt(bytes), '　　你好');
    });

    test('GBK 回退解码', () {
      final bytes = Uint8List.fromList(gbk.encode('第一章 测试\n中文内容'));
      expect(decodeTxt(bytes), '第一章 测试\n　　中文内容');
    });

    test('CRLF 归一化', () {
      final bytes = Uint8List.fromList(utf8.encode('a\r\nb\rc'));
      expect(decodeTxt(bytes), '　　a\n　　b\n　　c');
    });

    test('连续空格分隔的段落转成换行', () {
      final bytes = Uint8List.fromList(utf8.encode('第一段。    第二段。\n第三段。'));
      expect(decodeTxt(bytes), '　　第一段。\n　　第二段。\n　　第三段。');
    });

    test('正文首行缩进两字，章节标题行不缩进', () {
      final bytes = Uint8List.fromList(
          utf8.encode('第一章 开始\n正文第一段。\n第二章 转折\n正文第二段。'));
      expect(decodeTxt(bytes),
          '第一章 开始\n　　正文第一段。\n第二章 转折\n　　正文第二段。');
    });
  });

  group('splitChapters', () {
    test('标准章节标题', () {
      const text = '引子内容\n第一章 开始\n正文一\n第二章 转折\n正文二\n第3章 高潮\n正文三';
      final chapters = splitChapters(text);
      expect(chapters.length, 4);
      expect(chapters[0].title, '开头');
      expect(chapters[1].title, '第一章 开始');
      expect(chapters[2].title, '第二章 转折');
      expect(chapters[3].title, '第3章 高潮');
      expect(text.substring(chapters[1].start, chapters[1].end),
          '第一章 开始\n正文一\n');
    });

    test('无"第"字的章节标题', () {
      const text = '八十章 一码归一码\n正文A\n八十一章 帅不过三秒\n正文B';
      final chapters = splitChapters(text);
      expect(chapters.length, 2);
      expect(chapters[0].title, '八十章 一码归一码');
      expect(chapters[1].title, '八十一章 帅不过三秒');
    });

    test('数字+空格形式的章节标题', () {
      const text = '一 原来不是梦\n正文A\n十二 会抢戏的王固执\n正文B\n六百二十八章 终章\n正文C';
      final chapters = splitChapters(text);
      expect(chapters.length, 3);
      expect(chapters[0].title, '一 原来不是梦');
      expect(chapters[1].title, '十二 会抢戏的王固执');
      expect(chapters[2].title, '六百二十八章 终章');
    });

    test('正文行不会被误判成章节', () {
      const text = '一 标题一\n十六回眸一笑百媚生，这一回他转身便走。\n十年前的事情还历历在目，他叹了口气。\n二 标题二\n正文。';
      final chapters = splitChapters(text);
      expect(chapters.length, 2);
      expect(chapters[0].title, '一 标题一');
      expect(chapters[1].title, '二 标题二');
    });

    test('楔子/番外也能识别', () {
      const text = '楔子\n内容\n第一章 正文\n内容\n番外 后日谈\n内容';
      final chapters = splitChapters(text);
      expect(chapters.length, 3);
      expect(chapters[0].title, '楔子');
      expect(chapters[2].title, '番外 后日谈');
    });

    test('无章节标题时按篇幅兜底切分', () {
      final text = '一段文字。\n' * 2000;
      final chapters = splitChapters(text);
      expect(chapters.length, greaterThan(1));
      expect(chapters.first.start, 0);
      expect(chapters.last.end, text.length);
      // 章节连续无缝隙
      for (var i = 1; i < chapters.length; i++) {
        expect(chapters[i].start, chapters[i - 1].end);
      }
    });
  });

  group('paginateChapter', () {
    test('分页覆盖全文且无缝隙', () {
      final text = '这是测试正文。' * 500;
      final pages = paginateChapter(text,
          width: 300, height: 400, fontSize: 18);
      expect(pages.first.start, 0);
      expect(pages.last.end, text.length);
      for (var i = 1; i < pages.length; i++) {
        expect(pages[i].start, pages[i - 1].end);
      }
      expect(pages.length, greaterThan(1));
    });

    test('字号越大页数越多', () {
      final text = '这是测试正文。' * 500;
      final small = paginateChapter(text,
          width: 300, height: 400, fontSize: 14);
      final big = paginateChapter(text,
          width: 300, height: 400, fontSize: 28);
      expect(big.length, greaterThan(small.length));
    });

    test('空文本返回单页', () {
      final pages =
          paginateChapter('', width: 300, height: 400, fontSize: 18);
      expect(pages.length, 1);
    });

    test('增量分页结果与一次性分页一致', () {
      final text = '这是测试正文，用于验证增量分页。' * 400;
      final full = paginateChapter(text,
          width: 320, height: 480, fontSize: 20);
      final p = ChapterPaginator(text,
          width: 320, height: 480, fontSize: 20);
      while (!p.done) {
        p.advance(2);
      }
      expect(p.pages.length, full.length);
      for (var i = 0; i < full.length; i++) {
        expect(p.pages[i].start, full[i].start);
        expect(p.pages[i].end, full[i].end);
      }
    });
  });

  group('buildTtsSegments', () {
    test('按句切分且不超长', () {
      const text = '第一句话。第二句话！第三句话？最后一段没有标点';
      final segs = buildTtsSegments(text);
      expect(segs.length, 4);
      expect(segs.first.text, '第一句话。');
      expect(segs.last.text, '最后一段没有标点');
      for (final s in segs) {
        expect(s.end - s.start, lessThanOrEqualTo(241));
      }
    });

    test('长段落强制切分为不超过 240 字', () {
      final text = '很长的句子' * 100; // 500 字，无标点
      final segs = buildTtsSegments(text);
      expect(segs.length, greaterThanOrEqualTo(3));
      for (final s in segs) {
        expect(s.end - s.start, lessThanOrEqualTo(240));
      }
      expect(segs.first.start, 0);
      expect(segs.last.end, text.length);
    });

    test('空白段落被跳过', () {
      const text = '第一句。\n\n   \n第二句。';
      final segs = buildTtsSegments(text);
      expect(segs.length, 2);
      expect(segs[1].text, '第二句。');
    });

    test('右引号并入本句，不产生纯引号碎片', () {
      const text = '他说：“不去？”\n她说好。';
      final segs = buildTtsSegments(text);
      expect(segs.length, 2);
      expect(segs[0].text, '他说：“不去？”');
      expect(segs[1].text, '她说好。');
    });

    test('单独一行的右引号不成段', () {
      const text = '甲说好。\n”\n乙说好。';
      final segs = buildTtsSegments(text);
      expect(segs.length, 2);
      expect(segs[0].text, '甲说好。');
      expect(segs[1].text, '乙说好。');
    });
  });

  group('MusicApi', () {
    test('解析酷我 abslist（含嵌套结构与 HTML 实体）', () {
      const body =
          "{'HIT':'1','abslist':[{'DC_TARGETID':'474678847','ARTIST':'周杰伦','ALBUM':'','DURATION':'210','NAME':'花海','SONGNAME':'花海&nbsp;(DJ&nbsp;阿若版)','MUSICRID':'MUSIC_474678847','ONLINE':'1','SUBLIST':[],'audiobookpayinfo':{'download':'0','play':'0'}},{'DC_TARGETID':'1','ARTIST':'A &amp; B','DURATION':'30','NAME':'Don\\'t cry','ONLINE':'0'}],'TOTAL':'2'}";
      final items = MusicApi.parseKuwoAbslist(body);
      expect(items.length, 2);
      expect(items[0]['dc_targetid'], '474678847');
      expect(items[0]['songname'], '花海&nbsp;(DJ&nbsp;阿若版)');
      expect(items[0]['duration'], '210');
      expect(items[1]['online'], '0');
      expect(decodeHtmlEntities(items[1]['name'] ?? ''), "Don't cry");
      expect(decodeHtmlEntities('花海&nbsp;(DJ&nbsp;阿若版)'), '花海 (DJ 阿若版)');
      expect(decodeHtmlEntities('A &amp; B'), 'A & B');
    });

    test('无法解析的文本返回空列表', () {
      expect(MusicApi.parseKuwoAbslist('<html>hello</html>'), isEmpty);
      expect(MusicApi.parseKuwoAbslist("{'abslist':[]}"), isEmpty);
    });

    test('MusicTrack JSON 兼容旧歌单数据', () {
      final old = MusicTrack.fromJson({
        'id': 'x',
        'title': 't',
        'artist': 'a',
        'artworkUrl': '',
        'previewUrl': 'https://example.com/a.m4a',
        'durationMs': 1000,
      });
      expect(old.source, '');
      expect(old.needsResolve, isFalse);
      expect(old.previewUrl, 'https://example.com/a.m4a');
      expect(old.sourceLabel, '试听');
    });

    test('MusicTrack 带音源信息往返 JSON，酷我标记为需解析', () {
      const t = MusicTrack(
        id: 'kuwo:474678847',
        title: '花海',
        artist: '周杰伦',
        artworkUrl: '',
        previewUrl: '',
        durationMs: 210000,
        source: 'kuwo',
        sourceId: '474678847',
      );
      final back = MusicTrack.fromJson(t.toJson());
      expect(back.source, 'kuwo');
      expect(back.sourceId, '474678847');
      expect(back.needsResolve, isTrue);
      expect(back.sourceLabel, '酷我');
    });
  });
}
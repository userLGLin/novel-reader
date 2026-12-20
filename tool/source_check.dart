import 'package:novel_reader/source/kankeshuzhai_source.dart';
import 'package:novel_reader/source/source_base.dart';
import 'package:novel_reader/source/yuedusk_source.dart';

/// 书源适配器链路验证：搜索 -> 作者/目录 -> 章节列表 -> 正文
Future<void> main(List<String> args) async {
  final keyword = args.isNotEmpty ? args[0] : '大明';
  final a = BookSourceAdapter();

  final results = await a.search(keyword);
  print('搜索 "$keyword": ${results.length} 条');
  for (final b in results.take(3)) {
    print('  - ${b.title} | 作者=${b.author} | id=${b.bookId}');
  }
  if (results.isNotEmpty) {
    final first = results.first;
    final (t, au) = await a.bookInfo(first.bookId);
    final toc = await a.tocUrl(first.bookId);
    final chapters = await a.chapters(toc);
    print('第一本: $t 作者=$au 章节数=${chapters.length}');
    if (chapters.isNotEmpty) {
      final (_, content) = await a.fetchChapter(chapters.first.url);
      print('第一章正文 ${content.length} 字');
    }
  }

  // kankeshuzhai 链接解析 + 信息 + 目录 + 正文
  final id = KankeshuzhaiAdapter.parseBookId(
      'https://www.kankeshuzhai.com/book/JCCEAI-1.html');
  print('kanke parseBookId: $id');
  if (id != null) {
    final k = KankeshuzhaiAdapter();
    final (t, au) = await k.bookInfo(id);
    final toc = await k.tocUrl(id);
    final chapters = await k.chapters(toc);
    print('kanke: $t / $au / 共 ${chapters.length} 章  toc=$toc');
    print('  first=${chapters.first.title} ${chapters.first.url}');
    print('  last=${chapters.last.title} ${chapters.last.url}');
    if (chapters.isNotEmpty) {
      final (ct, cc) = await k.fetchChapter(chapters.first.url);
      print('  第一章标题: $ct 正文 ${cc.length} 字');
      final preview = cc.length > 100 ? cc.substring(0, 100) : cc;
      print('  预览: ${preview.replaceAll('\n', ' / ')}');
    }
  }
}

/// 引用占位，避免未使用告警
// ignore: unused_element
SourceAdapter _keep(SourceAdapter s) => s;

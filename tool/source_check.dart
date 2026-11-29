import 'package:novel_reader/source/yuedusk_source.dart';

/// 书源适配器链路验证：搜索 -> 作者/目录 -> 章节列表 -> 正文
Future<void> main(List<String> args) async {
  final keyword = args.isNotEmpty ? args[0] : '大明';
  final a = BookSourceAdapter();

  final results = await a.search(keyword);
  print('搜索 "$keyword": ${results.length} 条');
  for (final b in results.take(5)) {
    print('  - ${b.title} | 作者=${b.author} | 分类=${b.kind} | id=${b.bookId}');
  }
  if (results.isEmpty) return;

  final first = results.first;
  final author = await a.bookAuthor(first.bookId);
  final toc = await a.tocUrl(first.bookId);
  print('第一本: ${first.title} 作者=$author');
  print('目录页: $toc');

  final chapters = await a.chapters(toc);
  print('章节数: ${chapters.length}');
  for (final c in chapters.take(3)) {
    print('  - ${c.title} ${c.url}');
  }
  if (chapters.isEmpty) return;

  final content = await a.chapterContent(chapters.first.url);
  final preview =
      content.length > 120 ? content.substring(0, 120) : content;
  print('第一章正文 ${content.length} 字');
  print('预览: $preview');
}
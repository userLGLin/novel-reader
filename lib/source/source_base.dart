/// 书源抽象：每个站点实现一个适配器；书籍记录自身的 sourceName 以便后续更新/缓存

class SourceBookItem {
  final String bookId;
  final String title;
  final String author;
  final String kind;
  final String latestChapter;
  const SourceBookItem({
    required this.bookId,
    required this.title,
    this.author = '',
    this.kind = '',
    this.latestChapter = '',
  });
}

class SourceChapter {
  final String title;
  final String url;
  const SourceChapter(this.title, this.url);
}

abstract class SourceAdapter {
  /// 站点标识，写入 Book.sourceName
  String get id;

  /// 站内搜索（不支持搜索的站点返回空列表）
  Future<List<SourceBookItem>> search(String keyword);

  /// 详情页 / 目录入口地址
  Future<String> tocUrl(String bookId);

  /// 详情页元信息 (标题, 作者)
  Future<(String, String)> bookInfo(String bookId);

  /// 目录 -> 章节列表
  Future<List<SourceChapter>> chapters(String toc);

  /// 抓取一章：返回 (标题, 正文)。标题可能为空（沿用目录里的标题）
  Future<(String, String)> fetchChapter(String url);

  /// 可选：是否支持站内搜索
  bool get supportsSearch => true;
}

import 'package:flutter/material.dart';

import '../import_action.dart';
import '../source/kankeshuzhai_source.dart';
import '../source/registry.dart';
import '../source/source_base.dart';
import '../source/yuedusk_source.dart';
import '../store.dart';
import 'bookshelf_page.dart';
import 'reader_page.dart';

class SourcePage extends StatefulWidget {
  const SourcePage({super.key});

  @override
  State<SourcePage> createState() => _SourcePageState();
}

class _SourcePageState extends State<SourcePage> {
  final _kw = TextEditingController();
  final _link = TextEditingController();
  final _adapter = BookSourceAdapter(); // yuedusk 搜索
  List<SourceBookItem>? _results;
  bool _searching = false;

  /// 加入书架后先等这么多章缓存好再进入阅读
  static const _initialCache = 5;

  @override
  void dispose() {
    _kw.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final kw = _kw.text.trim();
    if (kw.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _searching = true;
      _results = null;
    });
    try {
      final list = await _adapter.search(kw);
      if (!mounted) return;
      setState(() => _results = list);
      if (list.isEmpty) showToast(context, '没有找到相关书籍');
    } catch (e) {
      if (mounted) showToast(context, '搜索失败：$e');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  /// 粘贴 kankeshuzhai 书籍链接/ID 直接添加
  Future<void> _openByLink() async {
    final input = _link.text.trim();
    if (input.isEmpty) return;
    final id = KankeshuzhaiAdapter.parseBookId(input);
    if (id == null) {
      showToast(context, '无法识别链接，请粘贴 kankeshuzhai.com 的书籍链接');
      return;
    }
    FocusScope.of(context).unfocus();
    final adapter = adapterFor('kankeshuzhai');
    _showLoading('正在获取书籍信息…');
    String title = '';
    String author = '';
    List<SourceChapter> chapters;
    try {
      final (t, a) = await adapter.bookInfo(id);
      title = t.isEmpty ? id : t;
      author = a;
      final toc = await adapter.tocUrl(id);
      chapters = await adapter.chapters(toc);
      if (chapters.isEmpty) throw Exception('目录为空');
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        showToast(context, '获取书籍失败：$e');
      }
      return;
    }
    if (!mounted) return;
    Navigator.pop(context);
    _confirmAndAdd(title, author, id, 'kankeshuzhai', chapters);
  }

  void _showLoading(String text) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        content: Row(
          children: [
            const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5)),
            const SizedBox(width: 16),
            Expanded(child: Text(text)),
          ],
        ),
      ),
    );
  }

  Future<void> _openBook(SourceBookItem item) async {
    _showLoading('正在获取目录…');
    String title = item.title;
    String author = item.author;
    List<SourceChapter> chapters;
    try {
      if (author.isEmpty || title.isEmpty) {
        final (t, a) = await _adapter.bookInfo(item.bookId);
        if (title.isEmpty) title = t;
        if (author.isEmpty) author = a;
      }
      final toc = await _adapter.tocUrl(item.bookId);
      chapters = await _adapter.chapters(toc);
      if (chapters.isEmpty) throw Exception('目录为空');
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        showToast(context, '获取目录失败：$e');
      }
      return;
    }
    if (!mounted) return;
    Navigator.pop(context);
    _confirmAndAdd(title, author, item.bookId, 'yuedusk', chapters);
  }

  Future<void> _confirmAndAdd(String title, String author, String bookId,
      String sourceName, List<SourceChapter> chapters) async {
    if (!mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(
            '作者：${author.isEmpty ? '未知' : author}\n'
            '共 ${chapters.length} 章\n\n'
            '加入书架后先缓存前 $_initialCache 章（几秒钟），'
            '即可开始阅读；其余章节在后台自动下载，'
            '全部完成后可完全离线阅读。',
            style: const TextStyle(height: 1.6)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('加入书架')),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    _showLoading('正在缓存前 $_initialCache 章…');
    try {
      final book = await Store.instance.addSourceBook(
        title: title,
        author: author,
        sourceBookId: bookId,
        sourceName: sourceName,
        chapters: chapters,
      );
      await Store.instance.waitCached(book, _initialCache);
      if (!mounted) return;
      Navigator.pop(context);
      showToast(context, '已加入书架，其余章节后台缓存中');
      Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ReaderPage(book: book)),
      );
    } catch (e) {
      if (mounted) {
        Navigator.pop(context);
        showToast(context, '加入书架失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('书源',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        centerTitle: false,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _kw,
                    textInputAction: TextInputAction.search,
                    onSubmitted: (_) => _search(),
                    decoration: InputDecoration(
                      hintText: '输入书名或作者',
                      isDense: true,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _searching ? null : _search,
                  child: const Text('搜索'),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _link,
                    style: const TextStyle(fontSize: 13),
                    decoration: InputDecoration(
                      hintText: '粘贴 kankeshuzhai 书籍链接',
                      hintStyle: const TextStyle(fontSize: 12),
                      isDense: true,
                      prefixIcon: const Icon(Icons.link, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _openByLink,
                  child: const Text('链接添加'),
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('搜索走 yeudusk.com；粘贴链接走 kankeshuzhai.com · 仅供个人阅读',
                  style: TextStyle(fontSize: 11, color: Colors.grey)),
            ),
          ),
          Expanded(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    final results = _results;
    if (results == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.travel_explore, size: 48, color: Colors.grey),
            SizedBox(height: 12),
            Text('搜索网络书源，或粘贴链接添加',
                style: TextStyle(fontSize: 15, color: Colors.grey)),
            SizedBox(height: 6),
            Text('加入书架秒进阅读，后台自动缓存全书',
                style: TextStyle(fontSize: 12, color: Colors.grey)),
          ],
        ),
      );
    }
    if (results.isEmpty) {
      return const Center(
          child: Text('没有结果', style: TextStyle(color: Colors.grey)));
    }
    return ListView.separated(
      padding: const EdgeInsets.only(top: 6, bottom: 24),
      itemCount: results.length,
      separatorBuilder: (_, __) =>
          const Divider(height: 1, indent: 16, endIndent: 16),
      itemBuilder: (context, i) {
        final b = results[i];
        return InkWell(
          onTap: () => _openBook(b),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BookCover(title: b.title, width: 42, height: 58),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(b.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (b.author.isNotEmpty) b.author,
                          if (b.kind.isNotEmpty) b.kind,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(fontSize: 12, color: Colors.grey),
                      ),
                      if (b.latestChapter.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text('最新：${b.latestChapter}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.grey)),
                      ],
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right, size: 18, color: Colors.grey),
              ],
            ),
          ),
        );
      },
    );
  }
}

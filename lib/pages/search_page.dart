import 'package:flutter/cupertino.dart';

import '../import_action.dart';
import '../source/kankeshuzhai_source.dart';
import '../source/registry.dart';
import '../source/source_base.dart';
import '../source/yuedusk_source.dart';
import '../store.dart';
import '../widgets/book_widgets.dart';
import 'reader_page.dart';

/// 书源搜索页：搜索 yeudusk + 粘贴链接添加 kankeshuzhai
class SearchPage extends StatefulWidget {
  final bool focusLink;
  const SearchPage({super.key, this.focusLink = false});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final _kw = TextEditingController();
  final _link = TextEditingController();
  final _linkFocus = FocusNode();
  final _adapter = BookSourceAdapter();

  List<SourceBookItem>? _results;
  bool _searching = false;

  static const _initialCache = 5;

  @override
  void initState() {
    super.initState();
    if (widget.focusLink) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _linkFocus.requestFocus();
      });
    }
  }

  @override
  void dispose() {
    _kw.dispose();
    _link.dispose();
    _linkFocus.dispose();
    super.dispose();
  }

  Future<void> _search(String kwRaw) async {
    final kw = kwRaw.trim();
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
    showLoadingDialog(context, '正在获取书籍信息…');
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
        Navigator.of(context).pop();
        showToast(context, '获取书籍失败：$e');
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    _confirmAndAdd(title, author, id, 'kankeshuzhai', chapters);
  }

  Future<void> _openBook(SourceBookItem item) async {
    showLoadingDialog(context, '正在获取目录…');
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
        Navigator.of(context).pop();
        showToast(context, '获取目录失败：$e');
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    _confirmAndAdd(title, author, item.bookId, 'yuedusk', chapters);
  }

  Future<void> _confirmAndAdd(String title, String author, String bookId,
      String sourceName, List<SourceChapter> chapters) async {
    if (!mounted) return;
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text(title),
        content: Text(
          '作者：${author.isEmpty ? '未知' : author}\n'
          '共 ${chapters.length} 章\n\n'
          '加入后先缓存前 $_initialCache 章（几秒钟）即可开始阅读，'
          '其余章节在后台自动下载。',
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('加入书架'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    showLoadingDialog(context, '正在缓存前 $_initialCache 章…');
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
      Navigator.of(context).pop();
      showToast(context, '已加入书架，其余章节后台缓存中');
      Navigator.of(context).push(
        CupertinoPageRoute(builder: (_) => ReaderPage(book: book)),
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop();
        showToast(context, '加入书架失败：$e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      navigationBar: const CupertinoNavigationBar(
        middle: Text('搜索书源'),
      ),
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            CupertinoSearchTextField(
              controller: _kw,
              placeholder: '搜索书名或作者（yeudusk）',
              onSubmitted: _search,
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: CupertinoTextField(
                    controller: _link,
                    focusNode: _linkFocus,
                    placeholder: '粘贴 kankeshuzhai 书籍链接',
                    style: const TextStyle(fontSize: 14),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 9),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(9),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                CupertinoButton(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 8),
                  color: const Color(0xFF007AFF),
                  borderRadius: BorderRadius.circular(9),
                  onPressed: _openByLink,
                  child: const Text('链接添加', style: TextStyle(fontSize: 14)),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              '搜索走 yeudusk.com；粘贴链接走 kankeshuzhai.com · 仅供个人阅读',
              style: TextStyle(
                fontSize: 11,
                color: Color(0xFF8E8E93),
                decoration: TextDecoration.none,
              ),
            ),
            const SizedBox(height: 14),
            _buildBody(),
          ],
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_searching) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(child: CupertinoActivityIndicator(radius: 14)),
      );
    }
    final results = _results;
    if (results == null) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Column(
          children: [
            Icon(CupertinoIcons.search, size: 46, color: Color(0xFFC7C7CC)),
            SizedBox(height: 10),
            Text(
              '搜索网络书源，或粘贴链接添加',
              style: TextStyle(
                fontSize: 14,
                color: Color(0xFF8E8E93),
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      );
    }
    if (results.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 60),
        child: Center(
          child: Text(
            '没有结果',
            style: TextStyle(
              color: Color(0xFF8E8E93),
              decoration: TextDecoration.none,
            ),
          ),
        ),
      );
    }
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < results.length; i++) ...[
            if (i > 0)
              const Padding(
                padding: EdgeInsets.only(left: 70),
                child: SizedBox(
                  height: 0.5,
                  child: ColoredBox(color: Color(0xFFE5E5EA)),
                ),
              ),
            _resultRow(results[i]),
          ],
        ],
      ),
    );
  }

  Widget _resultRow(SourceBookItem b) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _openBook(b),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCover(title: b.title, width: 42, height: 58),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    b.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF000000),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    [
                      if (b.author.isNotEmpty) b.author,
                      if (b.kind.isNotEmpty) b.kind,
                    ].join(' · '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF8E8E93),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  if (b.latestChapter.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      '最新：${b.latestChapter}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF8E8E93),
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 20),
              child: Icon(CupertinoIcons.chevron_forward,
                  size: 14, color: Color(0xFFC7C7CC)),
            ),
          ],
        ),
      ),
    );
  }
}
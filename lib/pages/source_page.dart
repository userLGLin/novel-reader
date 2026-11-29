import 'package:flutter/material.dart';

import '../import_action.dart';
import '../source/yuedusk_source.dart';
import '../store.dart';
import 'bookshelf_page.dart';

class SourcePage extends StatefulWidget {
  const SourcePage({super.key});

  @override
  State<SourcePage> createState() => _SourcePageState();
}

class _SourcePageState extends State<SourcePage> {
  final _kw = TextEditingController();
  final _adapter = BookSourceAdapter();
  List<SourceBookItem>? _results;
  bool _searching = false;

  @override
  void dispose() {
    _kw.dispose();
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

  Future<void> _openBook(SourceBookItem item) async {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5)),
            SizedBox(width: 16),
            Text('正在获取目录…'),
          ],
        ),
      ),
    );
    String author = item.author;
    List<SourceChapter> chapters;
    try {
      if (author.isEmpty) author = await _adapter.bookAuthor(item.bookId);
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

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.title),
        content: Text(
            '作者：${author.isEmpty ? '未知' : author}\n'
            '共 ${chapters.length} 章\n\n'
            '加入书架会下载全书正文并保存到本机，之后可离线阅读。',
            style: const TextStyle(height: 1.6)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text('加入书架（${chapters.length} 章）')),
        ],
      ),
    );
    if (ok == true) _download(item, author, chapters);
  }

  Future<void> _download(
      SourceBookItem item, String author, List<SourceChapter> chapters) async {
    var cancel = false;
    final progress = ValueNotifier<(int, int, int)>((0, chapters.length, 0));
    final buffer = <(String, String, String)>[];

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AlertDialog(
        title: Text('正在下载《${item.title}》',
            maxLines: 1, overflow: TextOverflow.ellipsis),
        content: ValueListenableBuilder<(int, int, int)>(
          valueListenable: progress,
          builder: (_, v, __) {
            final (done, total, failed) = v;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                    value: total > 0 ? done / total : null),
                const SizedBox(height: 12),
                Text('第 $done / $total 章'
                    '${failed > 0 ? '（跳过 $failed 章）' : ''}'),
              ],
            );
          },
        ),
        actions: [
          TextButton(
              onPressed: () => cancel = true, child: const Text('取消')),
        ],
      ),
    );

    var failed = 0;
    for (var i = 0; i < chapters.length; i++) {
      if (cancel) break;
      final ch = chapters[i];
      try {
        final content = await _adapter.chapterContent(ch.url);
        if (content.trim().isEmpty) throw Exception('空内容');
        buffer.add((
          ch.title.isEmpty ? '第 ${i + 1} 章' : ch.title,
          ch.url,
          content
        ));
      } catch (_) {
        failed++;
      }
      progress.value = (i + 1, chapters.length, failed);
      await Future.delayed(const Duration(milliseconds: 120));
    }

    if (!mounted) return;
    Navigator.pop(context);
    if (cancel) {
      showToast(context, '已取消下载');
      return;
    }
    if (buffer.isEmpty) {
      showToast(context, '下载失败：没有获取到任何章节');
      return;
    }
    try {
      await Store.instance.addSourceBook(
          title: item.title,
          author: author,
          sourceBookId: item.bookId,
          chapters: buffer);
      if (mounted) {
        showToast(
            context,
            '已加入书架《${item.title}》'
            '（成功 ${buffer.length} 章${failed > 0 ? '，跳过 $failed 章' : ''}）');
      }
    } catch (e) {
      if (mounted) showToast(context, '保存失败：$e');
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
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('第三方书源 · 来自 yeudusk.com，仅供个人阅读',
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
            Text('搜索网络书源',
                style: TextStyle(fontSize: 15, color: Colors.grey)),
            SizedBox(height: 6),
            Text('找到的书可整本下载后离线阅读',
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
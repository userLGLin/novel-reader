import 'package:flutter/cupertino.dart';

import '../import_action.dart';
import '../models.dart';
import '../store.dart';
import '../widgets/book_widgets.dart';
import 'reader_page.dart';
import 'search_page.dart';

/// 小说 Tab：书架 + 搜索/导入入口
class NovelsPage extends StatefulWidget {
  const NovelsPage({super.key});

  @override
  State<NovelsPage> createState() => _NovelsPageState();
}

class _NovelsPageState extends State<NovelsPage> {
  final _store = Store.instance;
  final _scroll = ScrollController();
  bool _importing = false;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _import() async {
    setState(() => _importing = true);
    try {
      final name = await pickAndImportTxt(context);
      if (name != null && mounted) showToast(context, '已导入《$name》');
    } catch (e) {
      if (mounted) showToast(context, '导入失败：$e');
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _confirmDelete(Book book) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('删除这本书？'),
        content: Text('《${book.title}》和阅读进度将被删除，不可恢复。'),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok == true) await _store.delete(book);
  }

  void _open(Book book) {
    Navigator.of(context).push(
      CupertinoPageRoute(builder: (_) => ReaderPage(book: book)),
    );
  }

  Future<void> _checkUpdate(Book book) async {
    try {
      final added = await _store.checkUpdates(book);
      if (!mounted) return;
      if (added == 0) {
        showToast(context, '已经是最新章节');
      } else {
        showToast(context, '发现 $added 章新章节，已在后台缓存');
      }
    } catch (e) {
      if (mounted) showToast(context, '检查更新失败：$e');
    }
  }

  void _showAddSheet() {
    showCupertinoModalPopup(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('添加书籍'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              _import();
            },
            child: const Text('导入本地 TXT'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                CupertinoPageRoute(builder: (_) => const SearchPage()),
              );
            },
            child: const Text('搜索书源'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(ctx);
              Navigator.of(context).push(
                CupertinoPageRoute(
                    builder: (_) => const SearchPage(focusLink: true)),
              );
            },
            child: const Text('粘贴链接添加（看客书斋）'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      child: Stack(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: _store.revision,
            builder: (context, _, __) {
              final books = _store.books;
              return CustomScrollView(
                controller: _scroll,
                slivers: [
                  CupertinoSliverNavigationBar(
                    largeTitle: const Text('小说'),
                    trailing: CupertinoButton(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(36, 36),
                      onPressed: _showAddSheet,
                      child: const Icon(CupertinoIcons.add, size: 26),
                    ),
                  ),
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                      child: GestureDetector(
                        onTap: () => Navigator.of(context).push(
                          CupertinoPageRoute(
                              builder: (_) => const SearchPage()),
                        ),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE3E3E8),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Row(
                            children: [
                              Icon(CupertinoIcons.search,
                                  size: 18, color: Color(0xFF8E8E93)),
                              SizedBox(width: 6),
                              Text(
                                '搜索书源 / 粘贴链接',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF8E8E93),
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  if (books.isEmpty)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(CupertinoIcons.book,
                                size: 52, color: Color(0xFFC7C7CC)),
                            SizedBox(height: 12),
                            Text(
                              '书架空空如也',
                              style: TextStyle(
                                fontSize: 17,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF8E8E93),
                                decoration: TextDecoration.none,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              '点右上角 ＋ 导入 TXT 或搜索书源',
                              style: TextStyle(
                                fontSize: 13,
                                color: Color(0xFFAEAEB2),
                                decoration: TextDecoration.none,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverToBoxAdapter(
                      child: Container(
                        margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFFFFF),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (var i = 0; i < books.length; i++) ...[
                              if (i > 0)
                                const Padding(
                                  padding: EdgeInsets.only(left: 86),
                                  child: SizedBox(
                                    height: 0.5,
                                    child: ColoredBox(color: Color(0xFFE5E5EA)),
                                  ),
                                ),
                              BookRow(
                                book: books[i],
                                onTap: () => _open(books[i]),
                                onLongPress: () => _confirmDelete(books[i]),
                                onRefresh: books[i].sourceBookId != null
                                    ? () => _checkUpdate(books[i])
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          if (_importing)
            const Positioned.fill(
              child: ColoredBox(
                color: Color(0x33000000),
                child: Center(child: CupertinoActivityIndicator(radius: 16)),
              ),
            ),
        ],
      ),
    );
  }
}
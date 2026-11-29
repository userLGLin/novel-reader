import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../models.dart';
import '../pagination.dart';
import '../store.dart';
import '../themes.dart';
import '../tts/aliyun_tts.dart';
import '../tts/tts_controller.dart';

class ReaderPage extends StatefulWidget {
  final Book book;
  const ReaderPage({super.key, required this.book});

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  final _store = Store.instance;
  final _controller = PageController();
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  String _text = '';
  List<Chapter> _chapters = const [];
  int _chapterIndex = 0;
  int _offset = 0; // 当前章节内字符偏移
  List<PageSlice> _pages = const [PageSlice(0, 0)];
  int _contentStartInChapter = 0;
  int _currentPage = 0;
  String _cacheKey = '';
  int? _pendingJump;
  int? _downloadingChapter;
  bool _menuVisible = false;
  bool _loading = true;
  String? _error;
  TtsController? _tts;
  List<TtsSegment> _ttsSegments = const [];
  int _ttsSeg = 0;
  double _ttsSpeed = 1.0;
  bool _ttsPaused = false;
  Duration? _ttsRemaining;
  bool _drawerDescending = false;
  ScrollController? _drawerScroll;
  String _drawerScrollKey = '';
  Timer? _wakelockTimer;
  bool _wakelockActive = false;

  /// 章节分页缓存键前缀（含书名，跨实例复用）
  String _pageKey(int chapter, double w, double h) =>
      '${widget.book.id}|$chapter|$w|$h|${_store.fontSize}';

  String? _prefetchKey;
  ChapterPaginator? _prefetcher;
  bool _prefetchRunning = false;

  @override
  void initState() {
    super.initState();
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyWakelock());
  }

  /// 屏幕常亮：无操作超过设定时长后自动释放；任何触摸重新计时
  void _applyWakelock() {
    final v = _store.wakelockSeconds;
    _wakelockTimer?.cancel();
    if (v == 0) {
      if (_wakelockActive) {
        _wakelockActive = false;
        WakelockPlus.disable();
      }
      return;
    }
    if (!_wakelockActive) {
      _wakelockActive = true;
      WakelockPlus.enable();
    }
    if (v > 0) {
      _wakelockTimer = Timer(Duration(seconds: v), () {
        _wakelockActive = false;
        WakelockPlus.disable();
      });
    }
  }

  Future<void> _load() async {
    try {
      final text = await _store.loadText(widget.book);
      final chapters = _store.chaptersFor(widget.book, text);
      _text = text;
      _chapters = chapters;
      _chapterIndex = widget.book.chapterIndex.clamp(0, chapters.length - 1);
      _offset = widget.book.charOffset;
      _store.resumeDownload(widget.book);
      setState(() => _loading = false);
    } catch (e) {
      setState(() {
        _loading = false;
        _error = '打开失败：$e';
      });
    }
  }

  Chapter get _chapter => _chapters[_chapterIndex];
  ReaderTheme get _theme => readerThemes[_store.themeIndex];
  bool get _chapterMissing => _chapter.start < 0;
  bool get _chapterUnavailable =>
      _chapterMissing || _chapter.end > _text.length;

  /// 后台下载推进后，把内存里的正文与章节表同步到最新
  bool _reloading = false;
  Future<void> _reloadFromStore() async {
    if (_reloading) return;
    _reloading = true;
    try {
      final text = await _store.loadText(widget.book);
      final chapters = _store.chaptersFor(widget.book, text);
      if (!mounted) return;
      setState(() {
        _text = text;
        _chapters = chapters;
        _cacheKey = '';
      });
    } finally {
      _reloading = false;
    }
  }

  /// 取出某章的正文（剥掉与页眉重复的首行标题），返回 [正文, 章内起始偏移]
  (String, int) _chapterContent(int index) {
    final ch = _chapters[index];
    if (ch.start < 0) return ('', 0);
    var content = _text.substring(ch.start, ch.end);
    var contentStart = 0;
    final nl = content.indexOf('\n');
    if (nl > 0 && content.substring(0, nl).trim() == ch.title.trim()) {
      content = content.substring(nl + 1);
      contentStart = nl + 1;
    }
    return (content, contentStart);
  }

  /// 章节还没缓存：触发插队下载，完成后热刷新
  Future<void> _requestDownload(int index) async {
    if (_downloadingChapter == index) return;
    _downloadingChapter = index;
    final ok = await _store.ensureChapter(widget.book, index);
    _downloadingChapter = null;
    if (!mounted || !ok) return;
    final text = await _store.loadText(widget.book);
    final chapters = _store.chaptersFor(widget.book, text);
    setState(() {
      _text = text;
      _chapters = chapters;
      _cacheKey = '';
    });
  }

  /// 尺寸/字号/章节变化时重新分页，并定位到 _offset 所在页
  void _ensurePages(double w, double h) {
    final key = '$_chapterIndex|$w|$h|${_store.fontSize}';
    if (key == _cacheKey) return;
    _cacheKey = key;
    if (_chapterUnavailable) {
      _pages = const [PageSlice(0, 0)];
      _contentStartInChapter = 0;
      _pendingJump = 0;
      _currentPage = 0;
      if (_chapterMissing) {
        _requestDownload(_chapterIndex);
      } else {
        _reloadFromStore(); // 已下载但内存正文是旧版本
      }
      return;
    }
    final (content, contentStart) = _chapterContent(_chapterIndex);
    _contentStartInChapter = contentStart;
    final cached = PageCache.get(_pageKey(_chapterIndex, w, h));
    if (cached != null) {
      _pages = cached;
    } else {
      _pages = paginateChapter(content,
          width: w, height: h, fontSize: _store.fontSize);
      PageCache.put(_pageKey(_chapterIndex, w, h), _pages);
    }
    final rel = _offset - contentStart;
    var idx = rel <= 0 ? 0 : _pages.indexWhere((p) => rel < p.end);
    if (idx < 0) idx = _pages.length - 1;
    _pendingJump = idx;
    _currentPage = idx;
    _schedulePrefetch(w, h);
  }

  /// 分帧预热下一章：每次只算 2 页，避免可感知的卡顿
  void _schedulePrefetch(double w, double h) {
    final next = _chapterIndex + 1;
    if (next >= _chapters.length) return;
    if (_chapters[next].start < 0) {
      // 内容还没下载：提前让后台任务插队缓存
      _store.ensureChapter(widget.book, next);
      return;
    }
    final key = _pageKey(next, w, h);
    if (PageCache.get(key) != null) return;
    if (_prefetchRunning && _prefetchKey == key) return;
    final (content, _) = _chapterContent(next);
    _prefetchKey = key;
    _prefetcher = ChapterPaginator(content,
        width: w, height: h, fontSize: _store.fontSize);
    if (_prefetchRunning) return;
    _prefetchRunning = true;
    _runPrefetchStep();
  }

  void _runPrefetchStep() {
    if (!mounted) {
      _prefetchRunning = false;
      return;
    }
    final p = _prefetcher;
    if (p == null) {
      _prefetchRunning = false;
      return;
    }
    p.advance(2);
    if (p.done) {
      final key = _prefetchKey;
      if (key != null) PageCache.put(key, List.of(p.pages));
      _prefetcher = null;
      _prefetchKey = null;
      _prefetchRunning = false;
      return;
    }
    // 借渲染帧的空隙继续算
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _runPrefetchStep();
      WidgetsBinding.instance.scheduleFrame();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _scheduleJump() {
    final target = _pendingJump;
    if (target == null) return;
    _pendingJump = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_controller.hasClients) {
        _controller.jumpToPage(target);
      } else {
        _pendingJump = target; // 下一帧再试
      }
    });
  }

  void _onPageChanged(int idx) {
    _applyWakelock();
    setState(() {
      _currentPage = idx;
      _menuVisible = false;
    });
    final ch = _chapter;
    if (idx < _pages.length) {
      _offset = _contentStartInChapter + _pages[idx].start;
    } else {
      _offset = ch.end - ch.start; // 章末卡片
    }
    _saveProgress();
  }

  void _saveProgress() {
    _store.saveProgress(
      widget.book,
      chapterIndex: _chapterIndex,
      charOffset: _offset,
      absOffset: widget.book.charsBefore(_chapterIndex) +
          (_chapterUnavailable ? 0 : _offset),
      chapterTitle: _chapter.title,
    );
  }

  void _nextChapter() {
    if (_chapterIndex >= _chapters.length - 1) {
      _toast('已经是最后一章了');
      return;
    }
    setState(() {
      _chapterIndex++;
      _offset = 0;
      _cacheKey = '';
    });
    _saveProgress();
  }

  void _prevChapter() {
    if (_chapterIndex <= 0) {
      _toast('已经是第一章了');
      return;
    }
    setState(() {
      _chapterIndex--;
      _offset = _chapters[_chapterIndex].end - _chapters[_chapterIndex].start;
      _cacheKey = '';
    });
    _saveProgress();
  }

  void _jumpToChapter(int i) {
    setState(() {
      _chapterIndex = i;
      _offset = 0;
      _cacheKey = '';
    });
    _saveProgress();
  }

  void _nextPage() {
    if (_currentPage >= _pages.length - 1) {
      _nextChapter();
    } else {
      _controller.nextPage(
          duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _prevPage() {
    if (_currentPage <= 0) {
      _prevChapter();
    } else {
      _controller.previousPage(
          duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
    }
  }

  void _onTapUp(TapUpDetails d, double width) {
    _applyWakelock();
    final x = d.localPosition.dx;
    if (x < width / 3) {
      _prevPage();
    } else if (x > width * 2 / 3) {
      _nextPage();
    } else {
      setState(() => _menuVisible = !_menuVisible);
    }
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg), duration: const Duration(seconds: 1)));
  }

  void _changeFontSize(double delta) {
    final v = (_store.fontSize + delta).clamp(12.0, 32.0);
    if (v == _store.fontSize) return;
    _store.setFontSize(v);
    setState(() {}); // _ensurePages 会按新字号重排并保住当前位置
  }

  void _changeTheme(int i) {
    _store.setThemeIndex(i);
    setState(() {});
  }

  @override
  void dispose() {
    _prefetcher = null;
    _wakelockTimer?.cancel();
    if (_wakelockActive) WakelockPlus.disable();
    _drawerScroll?.dispose();
    _tts?.dispose();
    _controller.dispose();
    super.dispose();
  }

  bool get _ttsActive => _tts?.isActive ?? false;

  Future<void> _toggleTts() async {
    if (_ttsActive) {
      _tts?.cancelSleepTimer();
      await _tts?.stop();
      if (mounted) {
        setState(() {
          _ttsPaused = false;
          _ttsRemaining = null;
        });
        _toast('已停止听书');
      }
      return;
    }
    if (!_store.ttsConfigured) {
      _toast('请先在"我的 → 听书引擎"配置阿里云参数');
      return;
    }
    if (_chapterUnavailable) {
      _toast('本章还在加载中，请稍候');
      return;
    }
    await _startTtsFromCurrent();
  }

  Future<void> _startTtsFromCurrent() async {
    final (content, contentStart) = _chapterContent(_chapterIndex);
    final segments = buildTtsSegments(content);
    if (segments.isEmpty) {
      _toast('本章没有可朗读的内容');
      return;
    }
    final from = (_offset - contentStart).clamp(0, content.length);
    var index = segments.indexWhere((s) => s.end > from);
    if (index < 0) index = segments.length - 1;
    _ttsSegments = segments;
    _ttsSeg = index;
    _tts ??= TtsController()
      ..onError = (e) {
        if (mounted) {
          setState(() {});
          _toast(e);
        }
      }
      ..onFinished = _onTtsChapterEnd
      ..onProgress = (i, total) {
        if (!mounted) return;
        setState(() => _ttsSeg = i);
        _ensurePageFollowsTts();
      }
      ..onTimerTick = (remaining) {
        if (mounted) setState(() => _ttsRemaining = remaining);
      }
      ..onTimerEnd = () {
        if (mounted) {
          setState(() {
            _ttsRemaining = null;
            _ttsPaused = false;
          });
          _toast('定时结束，已停止朗读');
        }
      };
    final client = AliyunTts(
      appKey: _store.ttsAppKey,
      accessKeyId: _store.ttsAccessKeyId,
      accessKeySecret: _store.ttsAccessKeySecret,
      voice: _store.ttsVoice,
      speechRate: _store.ttsSpeechRate,
      pitchRate: _store.ttsPitchRate,
      volume: _store.ttsVolume,
    );
    await _tts!.start(client, segments, fromIndex: index);
    if (mounted) setState(() {});
  }

  Future<void> _onTtsChapterEnd() async {
    if (!mounted) return;
    if (_chapterIndex >= _chapters.length - 1) {
      setState(() {});
      _toast('已经是最后一章');
      return;
    }
    final next = _chapterIndex + 1;
    await _store.ensureChapter(widget.book, next);
    if (!mounted) return;
    final text = await _store.loadText(widget.book);
    final chapters = _store.chaptersFor(widget.book, text);
    if (!mounted) return;
    setState(() {
      _text = text;
      _chapters = chapters;
      _chapterIndex = next;
      _offset = 0;
      _cacheKey = '';
    });
    _saveProgress();
    await _startTtsFromCurrent();
  }

  /// 朗读游标移出当前页时自动翻页跟随
  void _ensurePageFollowsTts() {
    if (!_ttsActive || _ttsSeg >= _ttsSegments.length) return;
    if (_chapterUnavailable) return;
    final seg = _ttsSegments[_ttsSeg];
    var idx = _pages.indexWhere((p) => seg.start < p.end);
    if (idx < 0) idx = _pages.length - 1;
    if (idx != _currentPage) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _controller.hasClients) {
          _controller.jumpToPage(idx);
        }
      });
    }
  }

  /// 循环切换播放语速（实时生效）
  Future<void> _cycleTtsSpeed() async {
    const speeds = [0.75, 1.0, 1.25, 1.5, 2.0];
    var i = speeds.indexOf(_ttsSpeed);
    if (i < 0) i = 1;
    final next = speeds[(i + 1) % speeds.length];
    await _tts?.setSpeed(next);
    if (mounted) setState(() => _ttsSpeed = next);
  }

  Future<void> _toggleTtsPause() async {
    final t = _tts;
    if (t == null || !t.isActive) return;
    if (_ttsPaused) {
      await t.resume();
    } else {
      await t.pause();
    }
    if (mounted) setState(() => _ttsPaused = !_ttsPaused);
  }

  /// 定时停止选择
  void _showSleepTimerSheet() {
    final theme = _theme;
    showModalBottomSheet(
      context: context,
      backgroundColor: theme.panel,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in [15, 30, 45, 60])
              ListTile(
                leading: Icon(Icons.timer_outlined, color: theme.fg),
                title: Text('$m 分钟后停止',
                    style: TextStyle(color: theme.fg)),
                onTap: () {
                  Navigator.pop(ctx);
                  _tts?.startSleepTimer(Duration(minutes: m));
                  _toast('$m 分钟后停止朗读');
                },
              ),
            if (_ttsRemaining != null)
              ListTile(
                leading: Icon(Icons.timer_off_outlined, color: theme.fg),
                title: Text('关闭定时', style: TextStyle(color: theme.fg)),
                onTap: () {
                  Navigator.pop(ctx);
                  _tts?.cancelSleepTimer();
                },
              ),
          ],
        ),
      ),
    );
  }

  /// 听书浮条：语速 / 定时 / 暂停 / 停止
  Widget _buildTtsBar(ReaderTheme theme) {
    String two(int n) => n.toString().padLeft(2, '0');
    final remaining = _ttsRemaining;
    final speedLabel = ((_ttsSpeed * 100).round() / 100).toString();
    return Positioned(
      bottom: 28,
      left: 0,
      right: 0,
      child: Center(
        child: Material(
          color: theme.panel,
          elevation: 2,
          borderRadius: BorderRadius.circular(24),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: _cycleTtsSpeed,
                  child: Text('${speedLabel}×',
                      style: TextStyle(color: theme.fg, fontSize: 13)),
                ),
                TextButton.icon(
                  onPressed: _showSleepTimerSheet,
                  icon: Icon(Icons.timer_outlined, size: 16, color: theme.fg),
                  label: Text(
                    remaining != null
                        ? '${two(remaining.inMinutes)}:${two(remaining.inSeconds % 60)}'
                        : '定时',
                    style: TextStyle(color: theme.fg, fontSize: 13),
                  ),
                ),
                IconButton(
                  icon: Icon(_ttsPaused ? Icons.play_arrow : Icons.pause,
                      size: 20, color: theme.fg),
                  onPressed: _toggleTtsPause,
                ),
                IconButton(
                  icon: Icon(Icons.close, size: 20, color: theme.fg),
                  onPressed: _toggleTts,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = _theme;
    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: theme.bg,
      endDrawer: _buildChapterDrawer(theme),
      body: MediaQuery.withNoTextScaling(
        child: AnnotatedRegion(
        value: theme.brightness == Brightness.dark
            ? const SystemUiOverlayStyle(
                statusBarBrightness: Brightness.dark,
                statusBarIconBrightness: Brightness.light)
            : const SystemUiOverlayStyle(
                statusBarBrightness: Brightness.light,
                statusBarIconBrightness: Brightness.dark),
        child: SafeArea(
          child: _loading
              ? Center(child: CircularProgressIndicator(color: theme.sub))
              : _error != null
                  ? Center(
                      child: Text(_error!, style: TextStyle(color: theme.fg)))
                  : LayoutBuilder(builder: (context, c) {
                      const hPad = 20.0;
                      const headerH = 26.0;
                      const footerH = 26.0;
                      final contentW = c.maxWidth - hPad * 2;
                      // 预留 2px 安全余量，避免浮点舍入导致末行被裁
                      final contentH = c.maxHeight - headerH - footerH - 2;
                      _ensurePages(contentW, contentH);
                      _scheduleJump();
                      return Stack(
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTapUp: (d) => _onTapUp(d, c.maxWidth),
                            child: PageView.builder(
                              controller: _controller,
                              itemCount: _chapterUnavailable ? 1 : _pages.length + 1,
                              onPageChanged: _onPageChanged,
                              itemBuilder: (context, idx) {
                                if (_chapterUnavailable) {
                                  return Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        CircularProgressIndicator(
                                            color: theme.sub),
                                        const SizedBox(height: 16),
                                        Text('正在下载本章…',
                                            style: TextStyle(
                                                fontSize: 13,
                                                color: theme.sub)),
                                      ],
                                    ),
                                  );
                                }
                                if (idx >= _pages.length) {
                                  return _buildEndCard(theme);
                                }
                                final p = _pages[idx];
                                final pageText = _text.substring(
                                    _chapter.start +
                                        _contentStartInChapter +
                                        p.start,
                                    _chapter.start +
                                        _contentStartInChapter +
                                        p.end);
                                int? hStart;
                                int? hEnd;
                                if (_ttsActive &&
                                    _ttsSeg < _ttsSegments.length) {
                                  final seg = _ttsSegments[_ttsSeg];
                                  if (seg.end > p.start && seg.start < p.end) {
                                    hStart =
                                        seg.start > p.start ? seg.start - p.start : 0;
                                    hEnd = seg.end < p.end
                                        ? seg.end - p.start
                                        : p.end - p.start;
                                  }
                                }
                                return Padding(
                                  padding: const EdgeInsets.only(
                                      left: hPad,
                                      right: hPad,
                                      top: headerH,
                                      bottom: footerH),
                                  child: SizedBox.expand(
                                    child: CustomPaint(
                                      painter: PageTextPainter(
                                        text: pageText,
                                        style: readerTextStyle(
                                            _store.fontSize),
                                        color: theme.fg,
                                        highlightStart: hStart,
                                        highlightEnd: hEnd,
                                        highlightColor:
                                            theme.fg.withValues(alpha: 0.10),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                          // 页眉：章节名
                          Positioned(
                            top: 4,
                            left: hPad,
                            right: hPad,
                            child: Text(
                              _chapter.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: theme.sub),
                            ),
                          ),
                          // 页脚：页码 + 全书进度
                          Positioned(
                            bottom: 4,
                            left: hPad,
                            right: hPad,
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  '${(_currentPage + 1).clamp(1, _pages.length)}/${_pages.length}',
                                  style:
                                      TextStyle(fontSize: 12, color: theme.sub),
                                ),
                                Text(
                                  '${(_bookProgress * 100).toStringAsFixed(1)}%',
                                  style:
                                      TextStyle(fontSize: 12, color: theme.sub),
                                ),
                              ],
                            ),
                          ),
                          if ((_tts?.isActive ?? false) || _ttsRemaining != null)
                            _buildTtsBar(theme),
                          if (_menuVisible) _buildTopBar(theme),
                          if (_menuVisible) _buildBottomPanel(theme),
                        ],
                      );
                    }),
        ),
      ),
      ),
    );
  }

  double get _bookProgress {
    if (_text.isEmpty) return 0;
    return ((_chapter.start + _offset) / _text.length).clamp(0.0, 1.0);
  }

  Widget _buildEndCard(ReaderTheme theme) {
    final isLast = _chapterIndex >= _chapters.length - 1;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('本章完', style: TextStyle(fontSize: 16, color: theme.sub)),
          const SizedBox(height: 20),
          if (!isLast)
            OutlinedButton(
              onPressed: _nextChapter,
              style: OutlinedButton.styleFrom(
                foregroundColor: theme.fg,
                side: BorderSide(color: theme.sub),
              ),
              child: Text(
                '下一章：${_chapters[_chapterIndex + 1].title}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            )
          else
            Text('全书完', style: TextStyle(fontSize: 14, color: theme.sub)),
        ],
      ),
    );
  }

  Widget _buildTopBar(ReaderTheme theme) {
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        color: theme.panel,
        child: SafeArea(
          bottom: false,
          child: SizedBox(
            height: 48,
            child: Row(
              children: [
                IconButton(
                  icon: Icon(Icons.arrow_back, color: theme.fg),
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Expanded(
                  child: Text(
                    widget.book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 16, color: theme.fg),
                  ),
                ),
                IconButton(
                  icon: Icon(Icons.toc, color: theme.fg),
                  tooltip: '目录',
                  onPressed: () =>
                      _scaffoldKey.currentState?.openEndDrawer(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomPanel(ReaderTheme theme) {
    final maxPage = _pages.length - 1;
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Material(
        color: theme.panel,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    TextButton(
                      onPressed: _prevChapter,
                      child: Text('上一章',
                          style: TextStyle(color: theme.fg, fontSize: 13)),
                    ),
                    Expanded(
                      child: Slider(
                        value: _currentPage.clamp(0, maxPage).toDouble(),
                        min: 0,
                        max: maxPage < 1 ? 1 : maxPage.toDouble(),
                        divisions: maxPage < 1 ? null : maxPage,
                        activeColor: theme.fg,
                        inactiveColor: theme.sub.withValues(alpha: 0.4),
                        onChanged: maxPage < 1
                            ? null
                            : (v) => _controller.jumpToPage(v.round()),
                      ),
                    ),
                    TextButton(
                      onPressed: _nextChapter,
                      child: Text('下一章',
                          style: TextStyle(color: theme.fg, fontSize: 13)),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    IconButton(
                      icon: Icon(Icons.remove_circle_outline,
                          color: theme.fg, size: 22),
                      tooltip: '减小字号',
                      onPressed: () => _changeFontSize(-2),
                    ),
                    Text('${_store.fontSize.round()}',
                        style: TextStyle(color: theme.fg, fontSize: 14)),
                    IconButton(
                      icon: Icon(Icons.add_circle_outline,
                          color: theme.fg, size: 22),
                      tooltip: '增大字号',
                      onPressed: () => _changeFontSize(2),
                    ),
                    IconButton(
                      icon: Icon(
                          _ttsActive
                              ? Icons.headset
                              : Icons.headset_outlined,
                          color: _ttsActive
                              ? const Color(0xFFE53935)
                              : theme.fg,
                          size: 22),
                      tooltip: '听书',
                      onPressed: _toggleTts,
                    ),
                    const Spacer(),
                    for (var i = 0; i < readerThemes.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: GestureDetector(
                          onTap: () => _changeTheme(i),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: readerThemes[i].bg,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: i == _store.themeIndex
                                    ? theme.fg
                                    : theme.sub,
                                width: i == _store.themeIndex ? 2 : 1,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChapterDrawer(ReaderTheme theme) {
    const rowExtent = 44.0;
    final total = _chapters.length;
    final pos = _drawerDescending ? total - 1 - _chapterIndex : _chapterIndex;
    // 每次打开/切换排序都重建滚动控制器，直接定位到当前章
    final key = '$_chapterIndex|$_drawerDescending|$total';
    if (_drawerScrollKey != key) {
      _drawerScroll?.dispose();
      _drawerScroll = ScrollController(
          initialScrollOffset:
              (pos * rowExtent - 80).clamp(0.0, double.infinity));
      _drawerScrollKey = key;
    }
    return Drawer(
      backgroundColor: theme.panel,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Text('目录 · $total 章',
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: theme.fg)),
                  const Spacer(),
                  TextButton.icon(
                    icon: Icon(
                        _drawerDescending
                            ? Icons.sort
                            : Icons.sort_rounded,
                        size: 16,
                        color: theme.fg),
                    label: Text(
                      _drawerDescending ? '倒序' : '正序',
                      style: TextStyle(fontSize: 12, color: theme.fg),
                    ),
                    onPressed: () => setState(() {
                      _drawerDescending = !_drawerDescending;
                    }),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.builder(
                controller: _drawerScroll,
                itemExtent: rowExtent,
                itemCount: total,
                itemBuilder: (context, display) {
                  final i =
                      _drawerDescending ? total - 1 - display : display;
                  final selected = i == _chapterIndex;
                  return InkWell(
                    onTap: () {
                      Navigator.of(context).pop();
                      _jumpToChapter(i);
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _chapters[i].title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          color: selected ? theme.fg : theme.sub,
                          fontWeight: selected
                              ? FontWeight.bold
                              : FontWeight.normal,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
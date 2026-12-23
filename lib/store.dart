import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';
import 'music/music_models.dart';
import 'source/registry.dart';
import 'source/source_base.dart';

/// 本地存储：书籍元数据/设置放 SharedPreferences；
/// 正文在移动端存应用 Documents 目录的文件，Web 预览时存 prefs（仅供调试）。
class Store {
  Store._();
  static final Store instance = Store._();

  late SharedPreferences _prefs;
  final List<Book> books = [];

  /// 数据版本号：书籍增删或进度变化时自增，各页据此刷新
  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  /// 歌单（音乐模块）
  final List<MusicTrack> musicPlaylist = [];
  final ValueNotifier<int> musicRevision = ValueNotifier<int>(0);

  /// 最近打开书籍的正文本缓存（最多 2 本），重开秒进
  final Map<String, String> _textCache = {};

  double fontSize = 18;
  int themeIndex = 0;

  // 听书引擎（阿里云 TTS）
  String ttsAppKey = '';
  String ttsAccessKeyId = '';
  String ttsAccessKeySecret = '';
  String ttsVoice = 'xiaoyun';
  int ttsSpeechRate = 0; // -500..500
  int ttsPitchRate = 0; // -500..500
  int ttsVolume = 50; // 0..100

  /// 阅读页屏幕常亮：0=关闭，-1=一直常亮，其余为无操作后保持秒数
  int wakelockSeconds = 120;

  bool get ttsConfigured =>
      ttsAppKey.isNotEmpty &&
      ttsAccessKeyId.isNotEmpty &&
      ttsAccessKeySecret.isNotEmpty;

  Future<void> init() async {
    _prefs = await SharedPreferences.getInstance();
    fontSize = (_prefs.getDouble('fontSize') ?? 18).clamp(12, 32);
    themeIndex = (_prefs.getInt('themeIndex') ?? 0).clamp(0, 3);
    ttsAppKey = _prefs.getString('ttsAppKey') ?? '';
    ttsAccessKeyId = _prefs.getString('ttsAccessKeyId') ?? '';
    ttsAccessKeySecret = _prefs.getString('ttsAccessKeySecret') ?? '';
    ttsVoice = _prefs.getString('ttsVoice') ?? 'xiaoyun';
    ttsSpeechRate = _prefs.getInt('ttsSpeechRate') ?? 0;
    ttsPitchRate = _prefs.getInt('ttsPitchRate') ?? 0;
    ttsVolume = _prefs.getInt('ttsVolume') ?? 50;
    wakelockSeconds = _prefs.getInt('wakelockSeconds') ?? 120;
    final raw = _prefs.getString('books');
    if (raw != null) {
      try {
        final list = (jsonDecode(raw) as List)
            .map((e) => Book.fromJson(e as Map<String, dynamic>))
            .toList();
        books.addAll(list);
      } catch (_) {}
    }
    final rawMusic = _prefs.getString('musicPlaylist');
    if (rawMusic != null) {
      try {
        final list = (jsonDecode(rawMusic) as List)
            .map((e) => MusicTrack.fromJson(e as Map<String, dynamic>))
            .toList();
        musicPlaylist.addAll(list);
      } catch (_) {}
    }
    _sort();
    _resumeAll();
  }

  Future<void> _saveMusic() async {
    await _prefs.setString(
        'musicPlaylist', jsonEncode(musicPlaylist.map((t) => t.toJson()).toList()));
    musicRevision.value++;
  }

  bool inPlaylist(String id) => musicPlaylist.any((t) => t.id == id);

  /// 加歌单（按 id 去重）。返回是否新增
  Future<bool> addToPlaylist(MusicTrack track) async {
    if (inPlaylist(track.id)) return false;
    musicPlaylist.add(track);
    await _saveMusic();
    return true;
  }

  Future<void> removeFromPlaylist(String id) async {
    musicPlaylist.removeWhere((t) => t.id == id);
    await _saveMusic();
  }

  /// 启动时恢复未完成的书源后台下载
  void _resumeAll() {
    for (final b in books) {
      if (b.sourceBookId != null && !b.isFullyCached) {
        _ensureJob(b);
      }
    }
  }

  void _sort() {
    books.sort((a, b) => b.lastReadAt.compareTo(a.lastReadAt));
  }

  Future<void> _saveBooks() async {
    _sort();
    await _prefs.setString('books', jsonEncode(books.map((b) => b.toJson()).toList()));
  }

  Future<void> setFontSize(double v) async {
    fontSize = v.clamp(12, 32);
    await _prefs.setDouble('fontSize', fontSize);
  }

  Future<void> setThemeIndex(int i) async {
    themeIndex = i.clamp(0, 3);
    await _prefs.setInt('themeIndex', themeIndex);
  }

  Future<void> setWakelockSeconds(int v) async {
    wakelockSeconds = v;
    await _prefs.setInt('wakelockSeconds', wakelockSeconds);
  }

  Future<void> setTtsSettings({
    required String appKey,
    required String accessKeyId,
    required String accessKeySecret,
    required String voice,
    int speechRate = 0,
    int pitchRate = 0,
    int volume = 50,
  }) async {
    ttsAppKey = appKey.trim();
    ttsAccessKeyId = accessKeyId.trim();
    ttsAccessKeySecret = accessKeySecret.trim();
    ttsVoice = voice.trim().isEmpty ? 'xiaoyun' : voice.trim();
    ttsSpeechRate = speechRate.clamp(-500, 500);
    ttsPitchRate = pitchRate.clamp(-500, 500);
    ttsVolume = volume.clamp(0, 100);
    await _prefs.setString('ttsAppKey', ttsAppKey);
    await _prefs.setString('ttsAccessKeyId', ttsAccessKeyId);
    await _prefs.setString('ttsAccessKeySecret', ttsAccessKeySecret);
    await _prefs.setString('ttsVoice', ttsVoice);
    await _prefs.setInt('ttsSpeechRate', ttsSpeechRate);
    await _prefs.setInt('ttsPitchRate', ttsPitchRate);
    await _prefs.setInt('ttsVolume', ttsVolume);
  }

  Future<Directory> _booksDir() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory('${docs.path}/books');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<Book> importTxt(String fileName, Uint8List bytes) async {
    final text = decodeTxt(bytes);
    if (text.trim().isEmpty) {
      throw Exception('文件内容为空或无法识别编码');
    }
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    if (kIsWeb) {
      await _prefs.setString('text_$id', text);
    } else {
      final dir = await _booksDir();
      await File('${dir.path}/$id.txt').writeAsString(text, flush: true);
    }
    var title = fileName.split(RegExp(r'[\\/]')).last;
    if (title.toLowerCase().endsWith('.txt')) {
      title = title.substring(0, title.length - 4);
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    final chapters = splitChapters(text);
    final book = Book(
      id: id,
      title: title.isEmpty ? '未命名' : title,
      author: _extractAuthor(text),
      chapterTitles: [for (final c in chapters) c.title],
      chapterStarts: [for (final c in chapters) c.start],
      chapterLengths: [for (final c in chapters) c.end - c.start],
      addedAt: now,
      lastReadAt: now,
      totalChars: text.length,
    );
    books.add(book);
    await _saveBooks();
    revision.value++;
    return book;
  }

  // ================= 书源渐进下载 =================

  final Map<String, _DownloadJob> _jobs = {};

  /// 书源入库（流式）：只建元数据与空正文，随后后台按序缓存各章
  Future<Book> addSourceBook({
    required String title,
    String? author,
    required String sourceBookId,
    String? sourceName,
    required List<SourceChapter> chapters,
  }) async {
    final id = DateTime.now().millisecondsSinceEpoch.toString();
    if (kIsWeb) {
      await _prefs.setString('text_$id', '');
    } else {
      final dir = await _booksDir();
      await File('${dir.path}/$id.txt').writeAsString('', flush: true);
    }
    _textCache[id] = '';
    final now = DateTime.now().millisecondsSinceEpoch;
    final book = Book(
      id: id,
      title: title.isEmpty ? '未命名' : title,
      author: (author == null || author.isEmpty) ? null : author,
      chapterTitles: [for (final c in chapters) c.title],
      chapterStarts: List<int>.filled(chapters.length, -1, growable: true),
      sourceBookId: sourceBookId,
      sourceName: sourceName,
      chapterUrls: [for (final c in chapters) c.url],
      chapterLengths: List<int>.filled(chapters.length, 0, growable: true),
      addedAt: now,
      lastReadAt: now,
    );
    books.add(book);
    await _saveBooks();
    revision.value++;
    _startJob(book, chapters);
    return book;
  }

  void _startJob(Book book, List<SourceChapter> chapters) {
    _jobs[book.id] = _DownloadJob(book, chapters);
    _runJob(_jobs[book.id]!);
  }

  int? _nextMissing(Book book) {
    final starts = book.chapterStarts;
    if (starts == null) return null;
    for (var i = 0; i < starts.length; i++) {
      if (starts[i] < 0) return i;
    }
    return null;
  }

  Future<void> _runJob(_DownloadJob job) async {
    if (job.running) return;
    job.running = true;
    final adapter = adapterFor(job.book.sourceName);
    try {
      while (!job.cancelled) {
        final book = job.book;
        int? target;
        final pri = job.priority;
        if (pri != null) {
          job.priority = null;
          if (pri >= 0 &&
              pri < book.chapterStarts!.length &&
              book.chapterStarts![pri] < 0) {
            target = pri;
          }
        }
        target ??= _nextMissing(book);
        if (target == null) break;
        // 双任务竞争保护
        if (book.chapterStarts![target] >= 0) continue;
        final ch = job.chapters[target];
        var ok = false;
        for (var attempt = 0; attempt < 2 && !ok && !job.cancelled; attempt++) {
          try {
            final (fetchedTitle, content) = await adapter.fetchChapter(ch.url);
            if (content.trim().isEmpty) throw Exception('空内容');
            await _appendChapter(book, target,
                fetchedTitle.isNotEmpty ? fetchedTitle : ch.title, content);
            ok = true;
          } catch (_) {
            await Future.delayed(const Duration(milliseconds: 300));
          }
        }
        if (!ok) job.failed++;
        if (job.priority == null) {
          await Future.delayed(const Duration(milliseconds: 120));
        }
      }
    } finally {
      job.running = false;
      revision.value++;
      if (identical(_jobs[job.book.id], job) && _nextMissing(job.book) == null) {
        _jobs.remove(job.book.id);
      }
    }
  }

  Future<void> _appendChapter(
      Book book, int index, String title, String content) async {
    final sb = StringBuffer();
    final t = title.isEmpty ? '第 ${index + 1} 章' : title;
    sb.write(t);
    sb.write('\n\n');
    for (final line in content.split('\n')) {
      final l = line.trim();
      if (l.isEmpty) continue;
      sb.write('　　');
      sb.write(l);
      sb.write('\n');
    }
    sb.write('\n');
    final piece = sb.toString();

    final base = await loadText(book);
    final newText = '$base$piece';
    if (kIsWeb) {
      await _prefs.setString('text_${book.id}', newText);
    } else {
      final dir = await _booksDir();
      await File('${dir.path}/${book.id}.txt')
          .writeAsString(newText, flush: true);
    }
    _textCache[book.id] = newText;

    book.chapterTitles![index] = t;
    book.chapterStarts![index] = newText.length - piece.length;
    book.chapterLengths![index] = piece.length;
    book.totalChars = newText.length;
    await _saveBooks();
    if (index % 5 == 0) revision.value++;
  }

  void _ensureJob(Book book) {
    if (_jobs.containsKey(book.id)) return;
    final titles = book.chapterTitles;
    final urls = book.chapterUrls;
    if (titles == null || urls == null || titles.length != urls.length) return;
    _startJob(book, [
      for (var i = 0; i < titles.length; i++) SourceChapter(titles[i], urls[i])
    ]);
  }

  /// 打开书或书架时恢复未完成的下载
  void resumeDownload(Book book) {
    if (book.sourceBookId == null || book.isFullyCached) return;
    _ensureJob(book);
  }

  /// 确保某章已缓存（阅读器调用）：已缓存立即返回；否则插队并等待
  Future<bool> ensureChapter(Book book, int index,
      {Duration timeout = const Duration(seconds: 40)}) async {
    final starts = book.chapterStarts;
    if (starts == null || index < 0 || index >= starts.length) return false;
    if (starts[index] >= 0) return true;
    _ensureJob(book);
    _jobs[book.id]?.priority = index;
    final sw = Stopwatch()..start();
    while (sw.elapsed < timeout) {
      if (starts[index] >= 0) return true;
      final job = _jobs[book.id];
      if (job != null && !job.running) _runJob(job);
      await Future.delayed(const Duration(milliseconds: 150));
    }
    return false;
  }

  /// 等待前 count 章缓存完成（加入书架后进入阅读前使用）
  Future<void> waitCached(Book book, int count,
      {Duration timeout = const Duration(seconds: 30)}) async {
    final sw = Stopwatch()..start();
    while (sw.elapsed < timeout) {
      final starts = book.chapterStarts;
      if (starts == null) return;
      var ok = true;
      for (var i = 0; i < count && i < starts.length; i++) {
        if (starts[i] < 0) {
          ok = false;
          break;
        }
      }
      if (ok) return;
      await Future.delayed(const Duration(milliseconds: 150));
    }
  }

  /// 检查更新：把新章节加入队列后台缓存，返回新增章节数
  Future<int> checkUpdates(Book book) async {
    final bookId = book.sourceBookId;
    if (bookId == null) throw Exception('这本书不是书源下载的');
    final titles = book.chapterTitles;
    final urls = book.chapterUrls;
    final starts = book.chapterStarts;
    final lengths = book.chapterLengths;
    if (titles == null || urls == null || starts == null || lengths == null) {
      throw Exception('这本书缺少更新信息，请重新下载');
    }
    final adapter = adapterFor(book.sourceName);
    final toc = await adapter.tocUrl(bookId);
    final all = await adapter.chapters(toc);
    final fresh = [
      for (final c in all)
        if (!urls.contains(c.url)) c
    ];
    for (final ch in fresh) {
      titles.add(ch.title);
      urls.add(ch.url);
      starts.add(-1);
      lengths.add(0);
    }
    if (fresh.isNotEmpty) {
      await _saveBooks();
      revision.value++;
    }
    // 重建任务队列：包含新章节，也会重跑此前下载失败的章节
    final old = _jobs.remove(book.id);
    old?.cancelled = true;
    _ensureJob(book);
    return fresh.length;
  }

  /// 取章节表：优先用导入时存好的，没有（老数据）就现算并回写
  List<Chapter> chaptersFor(Book book, String text) {
    final titles = book.chapterTitles;
    final starts = book.chapterStarts;
    if (titles != null &&
        starts != null &&
        titles.isNotEmpty &&
        titles.length == starts.length) {
      var lengths = book.chapterLengths;
      if (lengths == null || lengths.length != starts.length) {
        // 老数据迁移：从相邻章节起点推导每章长度
        lengths = List<int>.filled(starts.length, 0);
        for (var i = 0; i < starts.length; i++) {
          if (starts[i] < 0) continue;
          final next = i + 1 < starts.length && starts[i + 1] >= 0
              ? starts[i + 1]
              : text.length;
          lengths[i] = next - starts[i];
        }
        book.chapterLengths = lengths;
        _saveBooks();
      }
      return [
        for (var i = 0; i < starts.length; i++)
          Chapter(
              titles[i],
              starts[i],
              starts[i] >= 0
                  ? starts[i] + (i < lengths.length ? lengths[i] : 0)
                  : -1)
      ];
    }
    final chapters = splitChapters(text);
    book.chapterTitles = [for (final c in chapters) c.title];
    book.chapterStarts = [for (final c in chapters) c.start];
    book.chapterLengths = [for (final c in chapters) c.end - c.start];
    _saveBooks();
    return chapters;
  }

  /// 从正文开头找 "作者：xxx"
  static String? _extractAuthor(String text) {
    final head = text.substring(0, text.length < 3000 ? text.length : 3000);
    final m = RegExp(r'作\s*者\s*[:：]\s*([^\n]{1,30})').firstMatch(head);
    final name = m?.group(1)?.trim();
    return (name == null || name.isEmpty) ? null : name;
  }

  Future<String> loadText(Book book) async {
    final hit = _textCache.remove(book.id);
    if (hit != null) {
      _textCache[book.id] = hit;
      return hit;
    }
    String text;
    if (kIsWeb) {
      text = _prefs.getString('text_${book.id}') ?? '';
    } else {
      final dir = await _booksDir();
      text = await File('${dir.path}/${book.id}.txt').readAsString();
    }
    _textCache[book.id] = text;
    while (_textCache.length > 2) {
      _textCache.remove(_textCache.keys.first);
    }
    return text;
  }

  Future<void> delete(Book book) async {
    books.removeWhere((b) => b.id == book.id);
    final job = _jobs.remove(book.id);
    job?.cancelled = true;
    _textCache.remove(book.id);
    if (kIsWeb) {
      await _prefs.remove('text_${book.id}');
    } else {
      final dir = await _booksDir();
      final f = File('${dir.path}/${book.id}.txt');
      if (await f.exists()) await f.delete();
    }
    await _saveBooks();
    revision.value++;
  }

  Future<void> saveProgress(
    Book book, {
    required int chapterIndex,
    required int charOffset,
    required int absOffset,
    String? chapterTitle,
  }) async {
    book.chapterIndex = chapterIndex;
    book.charOffset = charOffset;
    book.absOffset = absOffset;
    if (chapterTitle != null && chapterTitle.isNotEmpty) {
      book.chapterTitle = chapterTitle;
    }
    book.lastReadAt = DateTime.now().millisecondsSinceEpoch;
    await _saveBooks();
    revision.value++;
  }
}
/// 书源后台下载任务
class _DownloadJob {
  final Book book;
  final List<SourceChapter> chapters;
  int? priority; // 用户正在阅读、需要插队的章节
  int failed = 0;
  bool cancelled = false;
  bool running = false;
  _DownloadJob(this.book, this.chapters);
}

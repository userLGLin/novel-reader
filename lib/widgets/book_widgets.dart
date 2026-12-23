import 'package:flutter/cupertino.dart';

import '../models.dart';

const _coverPalettes = <List<Color>>[
  [Color(0xFF8D6E63), Color(0xFF4E342E)],
  [Color(0xFF7986CB), Color(0xFF303F9F)],
  [Color(0xFF4DB6AC), Color(0xFF00695C)],
  [Color(0xFFE57373), Color(0xFFB71C1C)],
  [Color(0xFF90A4AE), Color(0xFF455A64)],
  [Color(0xFF9575CD), Color(0xFF4527A0)],
];

class BookCover extends StatelessWidget {
  final String title;
  final double width;
  final double height;
  const BookCover(
      {super.key, required this.title, this.width = 60, this.height = 84});

  @override
  Widget build(BuildContext context) {
    final h = title.codeUnits.fold<int>(0, (a, b) => a + b);
    final colors = _coverPalettes[h % _coverPalettes.length];
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x2E000000),
            blurRadius: 5,
            offset: Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(6),
      alignment: Alignment.topCenter,
      child: Text(
        title,
        maxLines: 3,
        overflow: TextOverflow.ellipsis,
        textAlign: TextAlign.center,
        style: TextStyle(
          color: const Color(0xEBFFFFFF),
          fontSize: width / 6,
          fontWeight: FontWeight.w600,
          height: 1.4,
          decoration: TextDecoration.none,
        ),
      ),
    );
  }
}

/// iOS 风格书目行（书架 / 搜索结果共用）
class BookRow extends StatelessWidget {
  final Book book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onRefresh;
  final bool compact;
  final bool showChevron;
  const BookRow({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
    this.onRefresh,
    this.compact = false,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    final pct = book.progress * 100;
    const label = Color(0xFF000000);
    const secondary = Color(0xFF8E8E93);
    if (compact) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            children: [
              BookCover(title: book.title, width: 42, height: 58),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: label,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '读到 ${book.chapterTitle ?? '尚未开始'} · ${pct.toStringAsFixed(1)}%'
                      '${book.sourceBookId != null && !book.isFullyCached ? ' · 缓存 ${book.cachedCount}/${book.chapterTitles?.length ?? 0}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: secondary,
                        decoration: TextDecoration.none,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCover(title: book.title, width: 58, height: 80),
            const SizedBox(width: 12),
            Expanded(
              child: SizedBox(
                height: 80,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: label,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (book.author != null)
                      Text(
                        book.author!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: secondary,
                          decoration: TextDecoration.none,
                        ),
                      ),
                    const SizedBox(height: 2),
                    Text(
                      '读到 ${book.chapterTitle ?? '尚未开始'}'
                      '${book.sourceBookId != null && !book.isFullyCached ? ' · 缓存 ${book.cachedCount}/${book.chapterTitles?.length ?? 0}' : ''}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: secondary,
                        decoration: TextDecoration.none,
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(1.5),
                            child: Container(
                              height: 3,
                              color: const Color(0xFFE5E5EA),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: book.progress.clamp(0.0, 1.0),
                                child: const ColoredBox(
                                    color: Color(0xFFFF3B30),
                                    child: SizedBox.expand()),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '${pct.toStringAsFixed(1)}%',
                          style: const TextStyle(
                            fontSize: 11,
                            color: secondary,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            if (onRefresh != null)
              Padding(
                padding: const EdgeInsets.only(left: 6),
                child: CupertinoButton(
                  padding: EdgeInsets.zero,
                  minimumSize: const Size(30, 30),
                  onPressed: onRefresh,
                  child: const Icon(CupertinoIcons.arrow_clockwise,
                      size: 19, color: secondary),
                ),
              ),
            if (showChevron)
              const Padding(
                padding: EdgeInsets.only(left: 4, top: 30),
                child: Icon(CupertinoIcons.chevron_forward,
                    size: 14, color: Color(0xFFC7C7CC)),
              ),
          ],
        ),
      ),
    );
  }
}
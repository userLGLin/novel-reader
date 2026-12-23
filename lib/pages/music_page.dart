import 'package:flutter/cupertino.dart';

class MusicPage extends StatelessWidget {
  const MusicPage({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      child: CustomScrollView(
        slivers: const [
          CupertinoSliverNavigationBar(largeTitle: Text('音乐')),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.music_note_2,
                      size: 52, color: Color(0xFFC7C7CC)),
                  SizedBox(height: 12),
                  Text(
                    '音乐功能规划中',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF8E8E93),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '本地音乐播放与在线曲库，敬请期待',
                    style: TextStyle(
                      fontSize: 13,
                      color: Color(0xFFAEAEB2),
                      decoration: TextDecoration.none,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
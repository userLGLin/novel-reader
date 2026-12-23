import 'package:flutter/cupertino.dart';

class VideosPage extends StatelessWidget {
  const VideosPage({super.key});

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      child: CustomScrollView(
        slivers: const [
          CupertinoSliverNavigationBar(largeTitle: Text('影视')),
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(CupertinoIcons.play_rectangle,
                      size: 52, color: Color(0xFFC7C7CC)),
                  SizedBox(height: 12),
                  Text(
                    '影视功能规划中',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF8E8E93),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '本地视频播放与在线片库，敬请期待',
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
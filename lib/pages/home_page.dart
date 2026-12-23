import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Scaffold;

import '../widgets/mini_player.dart';
import 'music_page.dart';
import 'novels_page.dart';
import 'profile_page.dart';
import 'videos_page.dart';

/// 底部四栏（仅图标）：小说 / 音乐 / 影视 / 我的
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;

  static const _pages = [
    NovelsPage(),
    MusicPage(),
    VideosPage(),
    ProfilePage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      body: Stack(
        children: [
          IndexedStack(index: _index, children: _pages),
          const Positioned(
            left: 0,
            right: 0,
            bottom: 8,
            child: MiniPlayerBar(),
          ),
        ],
      ),
      bottomNavigationBar: CupertinoTabBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        activeColor: const Color(0xFF007AFF),
        inactiveColor: const Color(0xFF8E8E93),
        backgroundColor: const Color(0xF2FFFFFF),
        border: const Border(
          top: BorderSide(color: Color(0xFFC6C6C8), width: 0.4),
        ),
        items: const [
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.book),
            activeIcon: Icon(CupertinoIcons.book),
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.music_note),
            activeIcon: Icon(CupertinoIcons.music_note),
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.play_rectangle),
            activeIcon: Icon(CupertinoIcons.play_rectangle),
          ),
          BottomNavigationBarItem(
            icon: Icon(CupertinoIcons.person),
            activeIcon: Icon(CupertinoIcons.person_fill),
          ),
        ],
      ),
    );
  }
}
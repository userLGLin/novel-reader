import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';

import '../import_action.dart';
import '../store.dart';
import '../themes.dart';
import '../tts/aliyun_tts.dart';
import '../tts/tts_controller.dart';

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  final _store = Store.instance;

  late final TextEditingController _ttsAppKey =
      TextEditingController(text: _store.ttsAppKey);
  late final TextEditingController _ttsAk =
      TextEditingController(text: _store.ttsAccessKeyId);
  late final TextEditingController _ttsSk =
      TextEditingController(text: _store.ttsAccessKeySecret);
  late final TextEditingController _ttsVoice =
      TextEditingController(text: _store.ttsVoice);
  late final TextEditingController _ttsRate =
      TextEditingController(text: '${_store.ttsSpeechRate}');
  late final TextEditingController _ttsPitch =
      TextEditingController(text: '${_store.ttsPitchRate}');
  late final TextEditingController _ttsVolume =
      TextEditingController(text: '${_store.ttsVolume}');
  bool _secretVisible = false;
  bool _testing = false;
  bool _readingExpanded = false;
  bool _ttsExpanded = false;
  AudioPlayer? _testPlayer;

  @override
  void dispose() {
    _ttsAppKey.dispose();
    _ttsAk.dispose();
    _ttsSk.dispose();
    _ttsVoice.dispose();
    _ttsRate.dispose();
    _ttsPitch.dispose();
    _ttsVolume.dispose();
    _testPlayer?.dispose();
    super.dispose();
  }

  Future<void> _saveTts() async {
    await _store.setTtsSettings(
      appKey: _ttsAppKey.text,
      accessKeyId: _ttsAk.text,
      accessKeySecret: _ttsSk.text,
      voice: _ttsVoice.text,
      speechRate: int.tryParse(_ttsRate.text.trim()) ?? 0,
      pitchRate: int.tryParse(_ttsPitch.text.trim()) ?? 0,
      volume: int.tryParse(_ttsVolume.text.trim()) ?? 50,
    );
  }

  Future<void> _testTts() async {
    await _saveTts();
    if (!_store.ttsConfigured) {
      if (mounted) showToast(context, '请先填写 AppKey / AccessKeyId / AccessKeySecret');
      return;
    }
    setState(() => _testing = true);
    try {
      final client = AliyunTts(
        appKey: _store.ttsAppKey,
        accessKeyId: _store.ttsAccessKeyId,
        accessKeySecret: _store.ttsAccessKeySecret,
        voice: _store.ttsVoice,
        speechRate: _store.ttsSpeechRate,
        pitchRate: _store.ttsPitchRate,
        volume: _store.ttsVolume,
      );
      final bytes = await client.synthesize('你好，这是一段听书测试。');
      final path = await bytesToTempFile(bytes);
      _testPlayer ??= AudioPlayer();
      await _testPlayer!.setAudioSource(AudioSource.file(path));
      await _testPlayer!.play();
      if (mounted) showToast(context, '合成成功，正在播放测试语音');
    } catch (e) {
      if (mounted) {
        showToast(context, e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Widget _ttsField(String label, TextEditingController c,
      {bool secret = false}) {
    return TextField(
      controller: c,
      obscureText: secret && !_secretVisible,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        suffixIcon: secret
            ? IconButton(
                icon: Icon(
                    _secretVisible ? Icons.visibility_off : Icons.visibility,
                    size: 18),
                onPressed: () =>
                    setState(() => _secretVisible = !_secretVisible),
              )
            : null,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _ttsNumField(String label, TextEditingController c) {
    return TextField(
      controller: c,
      keyboardType: TextInputType.numberWithOptions(signed: true),
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(fontSize: 10),
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    );
  }

  Widget _sectionHeader(String title, bool expanded, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Text(title,
                style: const TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w600)),
            const Spacer(),
            Icon(expanded ? Icons.expand_less : Icons.expand_more,
                size: 20, color: Colors.grey),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = readerThemes[_store.themeIndex];
    return Scaffold(
      appBar: AppBar(
        title: const Text('我的',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600)),
        centerTitle: false,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _sectionHeader('阅读设置', _readingExpanded,
              () => setState(() => _readingExpanded = !_readingExpanded)),
          if (_readingExpanded) ...[
            const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Row(
                  children: [
                    const Text('字号', style: TextStyle(fontSize: 14)),
                    const Spacer(),
                    IconButton(
                      icon: const Icon(Icons.remove_circle_outline, size: 22),
                      onPressed: () async {
                        await _store.setFontSize(_store.fontSize - 2);
                        setState(() {});
                      },
                    ),
                    SizedBox(
                      width: 28,
                      child: Text('${_store.fontSize.round()}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 14)),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add_circle_outline, size: 22),
                      onPressed: () async {
                        await _store.setFontSize(_store.fontSize + 2);
                        setState(() {});
                      },
                    ),
                  ],
                ),
                Row(
                  children: [
                    const Text('背景', style: TextStyle(fontSize: 14)),
                    const Spacer(),
                    for (var i = 0; i < readerThemes.length; i++)
                      GestureDetector(
                        onTap: () async {
                          await _store.setThemeIndex(i);
                          setState(() {});
                        },
                        child: Container(
                          margin: const EdgeInsets.only(left: 12),
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: readerThemes[i].bg,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: i == _store.themeIndex
                                  ? const Color(0xFFE53935)
                                  : Colors.grey.shade300,
                              width: i == _store.themeIndex ? 2 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    const Text('屏幕常亮',
                        style: TextStyle(fontSize: 14)),
                    const Spacer(),
                    DropdownButton<int>(
                      value: _store.wakelockSeconds,
                      underline: const SizedBox(),
                      style:
                          const TextStyle(fontSize: 13, color: Colors.black87),
                      items: const [
                        DropdownMenuItem(value: 0, child: Text('关闭')),
                        DropdownMenuItem(value: 60, child: Text('1 分钟')),
                        DropdownMenuItem(value: 120, child: Text('2 分钟')),
                        DropdownMenuItem(value: 300, child: Text('5 分钟')),
                        DropdownMenuItem(value: -1, child: Text('一直常亮')),
                      ],
                      onChanged: (v) async {
                        if (v == null) return;
                        await _store.setWakelockSeconds(v);
                        setState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.bg,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '　　夜色渐深，书页翻动的声音轻得几乎听不见。预览效果随字号与背景实时变化。',
                    style: TextStyle(
                      fontSize: _store.fontSize,
                      height: 1.8,
                      color: theme.fg,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ],
          const SizedBox(height: 20),
          _sectionHeader('听书引擎（阿里云）', _ttsExpanded,
              () => setState(() => _ttsExpanded = !_ttsExpanded)),
          if (_ttsExpanded) ...[
            const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ttsField('AppKey', _ttsAppKey),
                const SizedBox(height: 10),
                _ttsField('AccessKeyId', _ttsAk),
                const SizedBox(height: 10),
                _ttsField('AccessKeySecret', _ttsSk, secret: true),
                const SizedBox(height: 10),
                _ttsField('音色（如 zhifeng_emo / xiaoyun）', _ttsVoice),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: _ttsNumField('语速 -500~500', _ttsRate)),
                    const SizedBox(width: 8),
                    Expanded(child: _ttsNumField('音调 -500~500', _ttsPitch)),
                    const SizedBox(width: 8),
                    Expanded(child: _ttsNumField('音量 0~100', _ttsVolume)),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () async {
                          await _saveTts();
                          if (mounted) showToast(context, '已保存');
                        },
                        child: const Text('保存'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: _testing ? null : _testTts,
                        child: Text(_testing ? '测试中…' : '保存并试听'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                const Text(
                    '参数仅保存在本机；需在阿里云开通"智能语音交互"服务。阅读页点耳机图标开始听书，从当前页朗读，当前句高亮、自动翻页，一章读完自动接下一章；熄屏或切到其他应用会继续播放，手动停止或倒计时结束才停。',
                    style: TextStyle(
                        fontSize: 11, color: Colors.grey, height: 1.5)),
              ],
            ),
          ),
          ],
          const SizedBox(height: 20),
          const Text('关于',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFFF7F7F7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: const [
                ListTile(
                  dense: true,
                  leading: Icon(Icons.info_outline, size: 20),
                  title: Text('版本', style: TextStyle(fontSize: 14)),
                  trailing: Text('1.0.0',
                      style: TextStyle(fontSize: 13, color: Colors.grey)),
                ),
                Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.phone_iphone, size: 20),
                  title: Text('数据存储', style: TextStyle(fontSize: 14)),
                  trailing: Text('仅保存在本机',
                      style: TextStyle(fontSize: 13, color: Colors.grey)),
                ),
                Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  dense: true,
                  leading: Icon(Icons.code, size: 20),
                  title: Text('开源仓库', style: TextStyle(fontSize: 14)),
                  trailing: Text('userLGLin/novel-reader',
                      style: TextStyle(fontSize: 13, color: Colors.grey)),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
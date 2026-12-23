import 'package:flutter/cupertino.dart';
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
  AudioPlayer? _testPlayer;
  bool _readingExpanded = false;
  bool _ttsExpanded = false;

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
      if (mounted) {
        showToast(context, '请先填写 AppKey / AccessKeyId / AccessKeySecret');
      }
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

  String _wakelockLabel(int v) {
    if (v == 0) return '关闭';
    if (v < 0) return '一直常亮';
    if (v % 60 == 0) return '${v ~/ 60} 分钟';
    return '$v 秒';
  }

  void _pickWakelock() {
    const options = [
      ('关闭', 0),
      ('1 分钟', 60),
      ('2 分钟', 120),
      ('5 分钟', 300),
      ('一直常亮', -1),
    ];
    showCupertinoModalPopup(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('屏幕常亮'),
        message: const Text('最后一次翻页/点击后，屏幕保持常亮多久'),
        actions: [
          for (final (label, v) in options)
            CupertinoActionSheetAction(
              onPressed: () async {
                Navigator.pop(ctx);
                await _store.setWakelockSeconds(v);
                if (mounted) setState(() {});
              },
              child: Text(label),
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

  Widget _card(String title, bool expanded, VoidCallback onToggle,
      Widget child) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(12),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onToggle,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 13, 14, 13),
              child: Row(
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF000000),
                      decoration: TextDecoration.none,
                    ),
                  ),
                  const Spacer(),
                  Icon(expanded ? CupertinoIcons.chevron_down :
                      CupertinoIcons.chevron_right,
                      size: 14, color: const Color(0xFFC7C7CC)),
                ],
              ),
            ),
          ),
          if (expanded) ...[
            const Padding(
              padding: EdgeInsets.only(left: 16, right: 16),
              child: SizedBox(
                height: 0.5,
                child: ColoredBox(color: Color(0xFFE5E5EA)),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: child,
            ),
          ],
        ],
      ),
    );
  }

  Widget _fieldRow(String label, Widget field) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF8E8E93),
              decoration: TextDecoration.none,
            ),
          ),
          const SizedBox(height: 4),
          field,
        ],
      ),
    );
  }

  Widget _input(TextEditingController c,
      {bool obscure = false, TextInputType? keyboard}) {
    return CupertinoTextField(
      controller: c,
      obscureText: obscure,
      keyboardType: keyboard,
      style: const TextStyle(fontSize: 14),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F7),
        borderRadius: BorderRadius.circular(8),
      ),
      suffix: obscure
          ? GestureDetector(
              onTap: () => setState(() => _secretVisible = !_secretVisible),
              child: Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Icon(
                    _secretVisible
                        ? CupertinoIcons.eye_slash
                        : CupertinoIcons.eye,
                    size: 18,
                    color: const Color(0xFF8E8E93)),
              ),
            )
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = readerThemes[_store.themeIndex];
    return CupertinoPageScaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      navigationBar: const CupertinoNavigationBar(
        backgroundColor: Color(0xFFF2F2F7),
        border: null,
      ),
      child: CustomScrollView(
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 110),
              child: Column(
                children: [
                  _card(
                    '阅读设置',
                    _readingExpanded,
                    () => setState(
                        () => _readingExpanded = !_readingExpanded),
                    Column(
                      children: [
                        Row(
                          children: [
                            const Text(
                              '字号',
                              style: TextStyle(
                                fontSize: 15,
                                color: Color(0xFF000000),
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const Spacer(),
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(34, 34),
                              onPressed: () async {
                                await _store
                                    .setFontSize(_store.fontSize - 2);
                                setState(() {});
                              },
                              child: const Icon(CupertinoIcons.minus_circle,
                                  size: 24, color: Color(0xFF007AFF)),
                            ),
                            SizedBox(
                              width: 30,
                              child: Text(
                                '${_store.fontSize.round()}',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF000000),
                                  decoration: TextDecoration.none,
                                ),
                              ),
                            ),
                            CupertinoButton(
                              padding: EdgeInsets.zero,
                              minimumSize: const Size(34, 34),
                              onPressed: () async {
                                await _store
                                    .setFontSize(_store.fontSize + 2);
                                setState(() {});
                              },
                              child: const Icon(CupertinoIcons.plus_circle,
                                  size: 24, color: Color(0xFF007AFF)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Text(
                              '背景',
                              style: TextStyle(
                                fontSize: 15,
                                color: Color(0xFF000000),
                                decoration: TextDecoration.none,
                              ),
                            ),
                            const Spacer(),
                            for (var i = 0; i < readerThemes.length; i++)
                              GestureDetector(
                                onTap: () async {
                                  await _store.setThemeIndex(i);
                                  setState(() {});
                                },
                                child: Container(
                                  margin: const EdgeInsets.only(left: 12),
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: readerThemes[i].bg,
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                      color: i == _store.themeIndex
                                          ? const Color(0xFF007AFF)
                                          : const Color(0xFFD1D1D6),
                                      width: i == _store.themeIndex ? 2 : 1,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _pickWakelock,
                          child: Row(
                            children: [
                              const Text(
                                '屏幕常亮',
                                style: TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF000000),
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const Spacer(),
                              Text(
                                _wakelockLabel(_store.wakelockSeconds),
                                style: const TextStyle(
                                  fontSize: 15,
                                  color: Color(0xFF8E8E93),
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const SizedBox(width: 4),
                              const Icon(CupertinoIcons.chevron_right,
                                  size: 13, color: Color(0xFFC7C7CC)),
                            ],
                          ),
                        ),
                        const SizedBox(height: 12),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.bg,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            '　　夜色渐深，书页翻动的声音轻得几乎听不见。预览效果随字号与背景实时变化。',
                            style: TextStyle(
                              fontSize: _store.fontSize,
                              height: 1.8,
                              color: theme.fg,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  _card(
                    '听书引擎（阿里云）',
                    _ttsExpanded,
                    () => setState(() => _ttsExpanded = !_ttsExpanded),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _fieldRow('AppKey', _input(_ttsAppKey)),
                        _fieldRow('AccessKeyId', _input(_ttsAk)),
                        _fieldRow('AccessKeySecret',
                            _input(_ttsSk, obscure: true)),
                        _fieldRow('音色（如 zhifeng_emo / xiaoyun）',
                            _input(_ttsVoice)),
                        Row(
                          children: [
                            Expanded(
                              child: _fieldRow('语速',
                                  _input(_ttsRate,
                                      keyboard: const TextInputType.numberWithOptions(
                                          signed: true))),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _fieldRow('音调',
                                  _input(_ttsPitch,
                                      keyboard: const TextInputType.numberWithOptions(
                                          signed: true))),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _fieldRow('音量',
                                  _input(_ttsVolume,
                                      keyboard: const TextInputType.numberWithOptions(
                                          signed: true))),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: CupertinoButton(
                                color: const Color(0xFFE5E5EA),
                                padding: const EdgeInsets.symmetric(
                                    vertical: 10),
                                borderRadius: BorderRadius.circular(10),
                                onPressed: () async {
                                  await _saveTts();
                                  if (mounted) showToast(context, '已保存');
                                },
                                child: const Text('保存',
                                    style: TextStyle(
                                        fontSize: 15,
                                        color: Color(0xFF007AFF))),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: CupertinoButton(
                                color: const Color(0xFF007AFF),
                                disabledColor: const Color(0xFFA9CFF5),
                                padding: const EdgeInsets.symmetric(
                                    vertical: 10),
                                borderRadius: BorderRadius.circular(10),
                                onPressed: _testing ? null : _testTts,
                                child: Text(
                                  _testing ? '测试中…' : '保存并试听',
                                  style: const TextStyle(
                                      fontSize: 15,
                                      color: Color(0xFFFFFFFF)),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        const Text(
                          '参数仅保存在本机；需在阿里云开通"智能语音交互"服务。阅读页点耳机图标开始听书，当前句高亮、自动翻页，熄屏或切到其他应用会继续播放。',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF8E8E93),
                            height: 1.5,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFFFF),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        _aboutRow(CupertinoIcons.info_circle, '版本', '1.0.0'),
                        const Padding(
                          padding: EdgeInsets.only(left: 44),
                          child: SizedBox(
                            height: 0.5,
                            child: ColoredBox(color: Color(0xFFE5E5EA)),
                          ),
                        ),
                        _aboutRow(CupertinoIcons.device_phone_portrait,
                            '数据存储', '仅保存在本机'),
                        const Padding(
                          padding: EdgeInsets.only(left: 44),
                          child: SizedBox(
                            height: 0.5,
                            child: ColoredBox(color: Color(0xFFE5E5EA)),
                          ),
                        ),
                        _aboutRow(CupertinoIcons.chevron_left_slash_chevron_right,
                            '开源仓库', 'userLGLin/novel-reader'),
                      ],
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

  Widget _aboutRow(IconData icon, String title, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: const Color(0xFF007AFF)),
          const SizedBox(width: 10),
          Text(
            title,
            style: const TextStyle(
              fontSize: 15,
              color: Color(0xFF000000),
              decoration: TextDecoration.none,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF8E8E93),
              decoration: TextDecoration.none,
            ),
          ),
        ],
      ),
    );
  }
}
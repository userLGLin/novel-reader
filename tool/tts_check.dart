import 'dart:io';

import 'package:novel_reader/tts/aliyun_tts.dart';

/// App 内真实 TTS 客户端链路验证
/// 用法: dart --packages=.dart_tool/package_config.json tool/tts_check.dart <AppKey> <AK> <SK>
Future<void> main(List<String> args) async {
  if (args.length < 3) {
    print('用法: dart tool/tts_check.dart <AppKey> <AK> <SK>');
    return;
  }
  final client = AliyunTts(
    appKey: args[0],
    accessKeyId: args[1],
    accessKeySecret: args[2],
    voice: 'xiaoyun',
  );
  final bytes = await client.synthesize('你好，这是 App 内听书引擎的验证语音，一二三四五。');
  File('app_tts_check.mp3').writeAsBytesSync(bytes);
  print('合成成功: ${bytes.length} bytes，已保存 app_tts_check.mp3');
}
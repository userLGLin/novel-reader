import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;

/// 阿里云智能语音 TTS 客户端：
/// CreateToken（AK/SK 签名）→ 合成 REST → MP3 字节
class AliyunTts {
  final String appKey;
  final String accessKeyId;
  final String accessKeySecret;
  final String voice;
  final int speechRate; // -500..500
  final int pitchRate; // -500..500
  final int volume; // 0..100

  AliyunTts({
    required this.appKey,
    required this.accessKeyId,
    required this.accessKeySecret,
    this.voice = 'xiaoyun',
    this.speechRate = 0,
    this.pitchRate = 0,
    this.volume = 50,
  });

  static String? _token;
  static String? _tokenAk;
  static DateTime? _tokenAt;

  Future<Uint8List> synthesize(String text) async {
    final token = await _ensureToken();
    final resp = await http
        .post(
          Uri.parse(
              'https://nls-gateway-cn-shanghai.aliyuncs.com/stream/v1/tts'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'appkey': appKey,
            'token': token,
            'text': text,
            'format': 'mp3',
            'voice': voice,
            'sample_rate': 16000,
            'speech_rate': speechRate,
            'pitch_rate': pitchRate,
            'volume': volume,
          }),
        )
        .timeout(const Duration(seconds: 20));
    final ct = resp.headers['content-type'] ?? '';
    if (ct.contains('json') || resp.statusCode != 200) {
      String msg = 'HTTP ${resp.statusCode}';
      try {
        final j = jsonDecode(utf8.decode(resp.bodyBytes));
        msg = '${j['message'] ?? j['Message'] ?? msg}';
      } catch (_) {}
      throw Exception('语音合成失败：$msg');
    }
    return resp.bodyBytes;
  }

  Future<String> _ensureToken() async {
    final now = DateTime.now();
    if (_token != null &&
        _tokenAk == accessKeyId &&
        _tokenAt != null &&
        now.difference(_tokenAt!).inHours < 22) {
      return _token!;
    }
    final nonceChars =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final rnd = Random.secure();
    final nonce = List.generate(24, (_) => nonceChars[rnd.nextInt(nonceChars.length)]).join();
    final utc = now.toUtc();
    final timestamp = '${utc.year.toString().padLeft(4, '0')}-'
        '${utc.month.toString().padLeft(2, '0')}-'
        '${utc.day.toString().padLeft(2, '0')}T'
        '${utc.hour.toString().padLeft(2, '0')}:'
        '${utc.minute.toString().padLeft(2, '0')}:'
        '${utc.second.toString().padLeft(2, '0')}Z';

    final params = <String, String>{
      'Action': 'CreateToken',
      'Version': '2019-02-28',
      'Format': 'JSON',
      'RegionId': 'cn-shanghai',
      'AccessKeyId': accessKeyId,
      'SignatureMethod': 'HMAC-SHA1',
      'SignatureVersion': '1.0',
      'SignatureNonce': nonce,
      'Timestamp': timestamp,
    };
    final canonical = (params.keys.toList()..sort())
        .map((k) => '${_percent(k)}=${_percent(params[k]!)}')
        .join('&');
    final stringToSign = 'GET&%2F&${_percent(canonical)}';
    final hmac = Hmac(sha1, utf8.encode('$accessKeySecret&'));
    params['Signature'] =
        base64Encode(hmac.convert(utf8.encode(stringToSign)).bytes);

    final query = (params.keys.toList()..sort())
        .map((k) => '${_percent(k)}=${_percent(params[k]!)}')
        .join('&');
    final resp = await http
        .get(Uri.parse('https://nls-meta.cn-shanghai.aliyuncs.com/?$query'))
        .timeout(const Duration(seconds: 15));
    final body = jsonDecode(utf8.decode(resp.bodyBytes));
    final token = body['Token']?['Id'] as String?;
    if (token == null) {
      throw Exception(
          '获取语音 Token 失败：${body['Message'] ?? resp.statusCode}（检查 AK/SK）');
    }
    _token = token;
    _tokenAk = accessKeyId;
    _tokenAt = now;
    return token;
  }

  static String _percent(String s) {
    return Uri.encodeComponent(s)
        .replaceAll('+', '%20')
        .replaceAll('*', '%2A')
        .replaceAll('%7E', '~')
        .replaceAll('!', '%21')
        .replaceAll("'", '%27')
        .replaceAll('(', '%28')
        .replaceAll(')', '%29');
  }
}
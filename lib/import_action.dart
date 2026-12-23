import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';

import 'store.dart';

/// 打开系统文件选择器导入一本 TXT。
/// 返回书名；用户取消返回 null；失败抛异常由调用方提示。
Future<String?> pickAndImportTxt(BuildContext context) async {
  final f = await FilePicker.pickFile(
    type: FileType.custom,
    allowedExtensions: ['txt'],
  );
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  final book = await Store.instance.importTxt(f.name, bytes);
  return book.title;
}

/// iOS 风格浮层提示（不依赖 Scaffold / SnackBar）
void showToast(BuildContext context, String msg) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;
  late OverlayEntry entry;
  entry = OverlayEntry(
    builder: (_) => Positioned(
      left: 0,
      right: 0,
      bottom: 110,
      child: IgnorePointer(
        child: Center(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 40),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: BoxDecoration(
              color: const Color(0xD91C1C1E),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              msg,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xF2FFFFFF),
                fontSize: 14,
                height: 1.4,
                decoration: TextDecoration.none,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  overlay.insert(entry);
  Timer(const Duration(milliseconds: 1900), () {
    try {
      entry.remove();
    } catch (_) {}
  });
}

/// iOS 风格全屏加载提示
Future<void> showLoadingDialog(BuildContext context, String text) {
  return showCupertinoDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => CupertinoAlertDialog(
      content: Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(),
            const SizedBox(height: 12),
            Text(text),
          ],
        ),
      ),
    ),
  );
}

String formatWan(int chars) {
  if (chars < 10000) return '$chars 字';
  return '${(chars / 10000).toStringAsFixed(1)} 万字';
}
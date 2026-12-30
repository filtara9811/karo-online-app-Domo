import 'package:flutter/services.dart';

/// WhatsApp par photo seedha us number ki chat me (jid), aur gallery me photo save.
class KoShare {
  static const _c = MethodChannel('ko_share');

  /// true = WhatsApp khul gaya. phone: 91XXXXXXXXXX (ya khali — tab contact chunna padega)
  static Future<bool> waImage(String path, {String phone = '', String text = ''}) async {
    try {
      return (await _c.invokeMethod<bool>('waImage', {'path': path, 'phone': phone, 'text': text})) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> share(String path, String mime, {String text = ''}) async {
    try {
      return (await _c.invokeMethod<bool>('share', {'path': path, 'mime': mime, 'text': text})) ?? false;
    } catch (_) {
      return false;
    }
  }

  /// Pictures/Karo Business me save — true = ho gaya
  static Future<bool> saveImage(String path, String name) async {
    try {
      return (await _c.invokeMethod<bool>('saveImage', {'path': path, 'name': name})) ?? false;
    } catch (_) {
      return false;
    }
  }
}

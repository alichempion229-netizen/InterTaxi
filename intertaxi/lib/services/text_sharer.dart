import 'package:flutter/services.dart';

/// Opens the phone's own share menu with a ready text.
abstract final class TextSharer {
  static const MethodChannel _channel = MethodChannel('intertaxi/phone');

  /// Returns false where there is no share menu.
  static Future<bool> share(String text) async {
    try {
      return await _channel.invokeMethod<bool>('shareText', text) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

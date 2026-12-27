import 'package:flutter/services.dart';

/// Opens an address in the phone's own browser.
abstract final class WebPage {
  static const MethodChannel _channel = MethodChannel('intertaxi/phone');

  /// Returns false when there is no browser.
  static Future<bool> open(Uri address) async {
    try {
      return await _channel.invokeMethod<bool>('openUrl', '$address') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

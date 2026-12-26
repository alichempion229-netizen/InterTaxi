import 'package:flutter/services.dart';

/// Opens the phone's own call app with a number already typed in.
abstract final class PhoneDialer {
  static const MethodChannel _channel = MethodChannel('intertaxi/phone');

  /// Keeps only what can be dialled. Saved numbers may miss the leading plus.
  static String normalize(String phone) {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final international =
        phone.trim().startsWith('+') ||
        (digits.length == 12 && digits.startsWith('992'));
    return international && digits.isNotEmpty ? '+$digits' : digits;
  }

  /// Returns false when there is no number or no call app.
  static Future<bool> open(String phone) async {
    final number = normalize(phone);
    if (number.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('dial', number) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }
}

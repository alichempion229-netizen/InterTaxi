import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// The passenger's last bookings, kept on the phone so the driver's number and
/// the car can be read without internet.
abstract final class BookingCache {
  static const _key = 'passenger_booking_cache';

  static Future<void> save(
    String phone,
    List<Map<String, dynamic>> bookings,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({'phone': phone, 'bookings': bookings}),
    );
  }

  static Future<List<Map<String, dynamic>>> load(String phone) async {
    final prefs = await SharedPreferences.getInstance();
    try {
      final saved = jsonDecode(prefs.getString(_key) ?? '') as Map;
      if (saved['phone'] != phone) return [];
      return (saved['bookings'] as List)
          .whereType<Map<String, dynamic>>()
          .toList();
    } catch (_) {
      return [];
    }
  }
}

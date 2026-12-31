import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/services/booking_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('keeps the bookings of the same phone only', () async {
    await BookingCache.save('992900000002', [
      {'id': 'b1', 'driver_phone': '992900000001', 'requested_seats': 2},
    ]);

    final saved = await BookingCache.load('992900000002');
    expect(saved.single['driver_phone'], '992900000001');
    expect(await BookingCache.load('992900000009'), isEmpty);
  });

  test('nothing saved means no bookings', () async {
    expect(await BookingCache.load('992900000002'), isEmpty);
  });
}

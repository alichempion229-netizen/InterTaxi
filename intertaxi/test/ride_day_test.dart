import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/utils/ride_day.dart';

void main() {
  final now = DateTime(2026, 12, 31, 22);

  test('today and tomorrow follow the calendar, also across the new year', () {
    final tonight = DateTime(2026, 12, 31, 23, 30);
    final morning = DateTime(2027, 1, 1, 7);

    expect(RideDay.today.includes(tonight, now), isTrue);
    expect(RideDay.today.includes(morning, now), isFalse);
    expect(RideDay.tomorrow.includes(morning, now), isTrue);
    expect(RideDay.tomorrow.includes(DateTime(2027, 1, 2), now), isFalse);
    expect(RideDay.all.includes(DateTime(2027, 3, 1), now), isTrue);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/utils/last_route_trip.dart';

Map<String, dynamic> _trip(String createdAt, String price, int seats, [int? sold]) => {
  'fromLocation': 'Бохтар',
  'toLocation': 'Душанбе',
  'price': price,
  'seats': seats,
  'completedSeats': sold,
  'createdAt': createdAt,
};

void main() {
  test('takes the newest trip on the same route with all its seats', () {
    final last = lastTripOnRoute([
      _trip('2026-12-01T08:00:00', '40', 4),
      _trip('2026-12-30T08:00:00', '50 сомонӣ', 1, 3),
      _trip('2026-12-10T08:00:00', '45', 4),
    ], 'Бохтар', 'Душанбе');

    expect(last?.price, '50');
    expect(last?.seats, 4);
  });

  test('knows nothing about the way back or a new route', () {
    final trips = [_trip('2026-12-01T08:00:00', '40', 4)];

    expect(lastTripOnRoute(trips, 'Душанбе', 'Бохтар'), isNull);
    expect(lastTripOnRoute(const [], 'Бохтар', 'Душанбе'), isNull);
  });
}

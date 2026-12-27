import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/utils/route_metrics.dart';

void main() {
  group('route metric formatting', () {
    test('formats meters and kilometers consistently', () {
      expect(formatRouteDistance(850), '850 м');
      expect(formatRouteDistance(123400), '123 км');
    });

    test('rounds duration before splitting hours and minutes', () {
      expect(formatRouteDuration(59 * 60 + 59), '1 соат');
      expect(formatRouteDuration(3 * 3600 + 42 * 60), '3 соат 42 дақ');
    });
  });

  test('arrival calculation rolls over midnight in Tajikistan time', () {
    final departure = DateTime(2026, 11, 23, 23, 30);
    final arrival = calculateArrival(departure, 90 * 60);
    expect(formatLocalDateTime(arrival), '01:00 24.11.2026');
  });

  test('a trip has departed once its Tajikistan time has passed', () {
    // 12:00 in Tajikistan.
    final now = DateTime.utc(2026, 12, 27, 7);
    expect(hasDeparted(DateTime.parse('2026-12-27T11:59:00'), now: now), isTrue);
    expect(hasDeparted(DateTime.parse('2026-12-27T12:01:00'), now: now), isFalse);
    expect(hasDeparted(DateTime.parse('2026-12-27T06:59:00Z'), now: now), isTrue);
    expect(hasDeparted(DateTime.parse('2026-12-27T07:01:00Z'), now: now), isFalse);
  });

  test('Kulob to Dushanbe uses mocked OSRM meters and seconds', () {
    final directDistance = haversineMeters(
      latitude1: 37.9146,
      longitude1: 69.7846,
      latitude2: 38.5598,
      longitude2: 68.7870,
    );
    final metrics = RouteMetrics.fromOsrm(
      {
        'routes': [
          {'distance': 201000, 'duration': 13500},
        ],
      },
      straightLineMeters: directDistance,
    );

    expect(metrics.isApproximate, isFalse);
    expect(metrics.distanceMeters, 201000);
    expect(metrics.durationSeconds, 13500);
    expect(metrics.distanceMeters, greaterThanOrEqualTo(directDistance));
    expect(formatRouteDistance(metrics.distanceMeters), '201 км');
    expect(formatRouteDuration(metrics.durationSeconds), '3 соат 45 дақ');
  });

  test('fallback labels a realistic estimate above straight-line distance', () {
    final directDistance = haversineMeters(
      latitude1: 37.9146,
      longitude1: 69.7846,
      latitude2: 38.5598,
      longitude2: 68.7870,
    );
    final estimate = RouteMetrics.estimate(directDistance);
    expect(estimate.isApproximate, isTrue);
    expect(estimate.distanceMeters, greaterThan(directDistance));
    expect(formatRouteDuration(estimate.durationSeconds), isNot('—'));
  });
}

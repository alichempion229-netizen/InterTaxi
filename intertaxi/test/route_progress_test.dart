import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/utils/route_progress.dart';
import 'package:latlong2/latlong.dart';

/// A point [east] and [north] metres from a spot near Dushanbe.
LatLng at(double east, [double north = 0]) =>
    LatLng(38.5 + north / 111320, 68.8 + east / 87120);

double eastOf(LatLng point) => (point.longitude - 68.8) * 87120;
double northOf(LatLng point) => (point.latitude - 38.5) * 111320;

void main() {
  RouteProgress straight() =>
      RouteProgress([for (var i = 0; i <= 20; i++) at(i * 100.0)]);

  /// Drives east from [from] to [to], one fix every 40 metres.
  void drive(RouteProgress progress, double from, double to, [double north = 0]) {
    for (var x = from; x <= to; x += 40) {
      progress.update(at(x, north));
    }
  }

  test('the line starts at the car, so the driven part is gone', () {
    final progress = straight();
    drive(progress, 0, 640);

    expect(eastOf(progress.remaining.first), closeTo(640, 2));
    expect(eastOf(progress.remaining.last), closeTo(2000, 2));
    expect(progress.remaining.every((p) => eastOf(p) >= 638), isTrue);
  });

  test('the line never grows back', () {
    final progress = straight();
    drive(progress, 0, 640);
    progress.update(at(400));

    expect(eastOf(progress.remaining.first), closeTo(640, 2));
  });

  test('driving away from the road keeps the line', () {
    final progress = straight();
    drive(progress, 0, 200);
    drive(progress, 240, 600, 300);

    expect(eastOf(progress.remaining.first), closeTo(200, 2));
  });

  test('an inaccurate fix is ignored', () {
    final progress = straight();
    progress.update(at(90), accuracy: 500);

    expect(eastOf(progress.remaining.first), closeTo(0, 2));
  });

  test('a switchback beside the car is not skipped to', () {
    // Out 400 m, up 30 m, and back: a mountain hairpin.
    final progress = RouteProgress([at(0), at(400), at(400, 30), at(0, 30)]);
    progress.update(at(0));
    drive(progress, 40, 200);
    // GPS noise puts the car closer to the returning leg.
    progress.update(at(210, 20));

    expect(northOf(progress.remaining.first), closeTo(0, 2));
    expect(progress.remaining.length, 4);
  });

  test('after a gap it catches up once the car is seen moving on', () {
    final progress = straight();
    progress.update(at(900));
    expect(eastOf(progress.remaining.first), closeTo(0, 2));
    progress.update(at(940));

    expect(eastOf(progress.remaining.first), closeTo(940, 2));
  });

  test('crossing the road far ahead removes nothing', () {
    final progress = straight();
    for (final north in [-40.0, -20.0, 0.0, 20.0, 40.0]) {
      progress.update(at(900, north));
    }

    expect(eastOf(progress.remaining.first), closeTo(0, 2));
  });

  test('the line is gone at the destination', () {
    final progress = straight();
    drive(progress, 0, 2000);

    expect(progress.remaining.length, lessThan(2));
  });
}

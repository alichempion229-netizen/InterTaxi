import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

typedef _Match = ({int segment, double fraction, double along, double off});

/// How much of a route the car has driven. It only moves forward, and only
/// while the car is on the road, so GPS noise cannot eat the line ahead.
class RouteProgress {
  RouteProgress(this.route);

  final List<LatLng> route;

  /// A fix further than this from the road is not on it.
  static const _onRoadMeters = 60.0;

  /// Fixes worse than this say too little about where the car is.
  static const _worstAccuracyMeters = 100.0;

  int _segment = 0;
  double _fraction = 0;
  LatLng? _lastOnRoad;

  /// A match far ahead, waiting for a second fix to confirm it.
  _Match? _candidate;

  /// The part still ahead of the car.
  List<LatLng> get remaining {
    if (route.length < 2) return route;
    if (_segment >= route.length - 2 && _fraction >= 0.999) return const [];
    return [
      _point(_segment, _fraction),
      ...route.skip(_segment + 1),
    ];
  }

  void update(LatLng position, {double accuracy = 0}) {
    if (route.length < 2 || accuracy > _worstAccuracyMeters) return;

    // The car can only be a little further along than it has moved.
    final moved = _lastOnRoad == null
        ? 0.0
        : const Distance().as(LengthUnit.Meter, _lastOnRoad!, position);
    final reach = math.max(100.0, moved * 1.5 + 50);

    final near = _match(position, reach);
    if (near != null) {
      _accept(near, position);
      return;
    }

    // Further ahead: the app was away, or the trip began along the way. Two
    // fixes moving along the road are needed, so a crossing does not count.
    final far = _match(position, double.infinity);
    final before = _candidate;
    _candidate = far;
    if (far == null || before == null) return;
    final step = far.along - before.along;
    if (step >= 10 && step <= 500) _accept(far, position);
  }

  void _accept(_Match match, LatLng position) {
    _segment = match.segment;
    _fraction = match.fraction;
    _lastOnRoad = position;
    _candidate = null;
  }

  /// The closest place on the first stretch of road near [position], looking
  /// no further than [reach] metres ahead.
  _Match? _match(LatLng position, double reach) {
    // Flat metres around the car; precise enough over these distances.
    const metersPerDegree = 111320.0;
    final eastScale =
        metersPerDegree * math.cos(position.latitude * math.pi / 180);
    double x(LatLng p) => (p.longitude - position.longitude) * eastScale;
    double y(LatLng p) => (p.latitude - position.latitude) * metersPerDegree;

    _Match? best;
    var along = 0.0;
    for (var i = _segment; i < route.length - 1; i++) {
      final ax = x(route[i]), ay = y(route[i]);
      final dx = x(route[i + 1]) - ax, dy = y(route[i + 1]) - ay;
      final squared = dx * dx + dy * dy;
      final length = math.sqrt(squared);
      final from = i == _segment ? _fraction : 0.0;
      // Never look past [reach], even inside one long segment.
      final to = length == 0
          ? 1.0
          : math.min(1.0, from + math.max(0.0, reach - along) / length);
      final closest = squared == 0 ? 0.0 : -(ax * dx + ay * dy) / squared;
      final fraction = closest.clamp(from, math.max(from, to)).toDouble();
      final px = ax + dx * fraction, py = ay + dy * fraction;
      final off = math.sqrt(px * px + py * py);
      if (off <= _onRoadMeters) {
        if (best == null || off < best.off) {
          best = (
            segment: i,
            fraction: fraction,
            along: along + (fraction - from) * length,
            off: off,
          );
        }
      } else if (best != null && reach.isInfinite) {
        break;
      }
      along += (1 - from) * length;
      if (along >= reach) break;
    }
    return best;
  }

  LatLng _point(int segment, double fraction) {
    final a = route[segment], b = route[segment + 1];
    return LatLng(
      a.latitude + (b.latitude - a.latitude) * fraction,
      a.longitude + (b.longitude - a.longitude) * fraction,
    );
  }
}

import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:math' as math;

/// Route values are normalized to meters and seconds throughout the app.
class RouteMetrics {
  const RouteMetrics({
    required this.distanceMeters,
    required this.durationSeconds,
    required this.isApproximate,
  });

  final double distanceMeters;
  final double durationSeconds;
  final bool isApproximate;

  static const double fallbackRoadFactor = 1.3;
  static const double fallbackAverageSpeedKmh = 40;

  factory RouteMetrics.fromOsrm(
    Map<String, dynamic> response, {
    required double straightLineMeters,
  }) {
    final routes = response['routes'];
    if (routes is! List || routes.isEmpty || routes.first is! Map) {
      throw const FormatException('OSRM response contains no route');
    }
    final route = Map<String, dynamic>.from(routes.first as Map);
    final distance = route['distance'];
    final duration = route['duration'];
    if (distance is! num || duration is! num ||
        !distance.isFinite || !duration.isFinite ||
        distance <= 0 || duration <= 0) {
      throw const FormatException('OSRM route metrics are invalid');
    }
    return RouteMetrics(
      distanceMeters: math.max(distance.toDouble(), straightLineMeters).toDouble(),
      durationSeconds: duration.toDouble(),
      isApproximate: false,
    );
  }

  factory RouteMetrics.estimate(double straightLineMeters) {
    final distance = math.max(0, straightLineMeters).toDouble() * fallbackRoadFactor;
    final speedMetersPerSecond = fallbackAverageSpeedKmh * 1000 / 3600;
    return RouteMetrics(
      distanceMeters: distance,
      durationSeconds: distance / speedMetersPerSecond,
      isApproximate: true,
    );
  }
}

double haversineMeters({
  required double latitude1,
  required double longitude1,
  required double latitude2,
  required double longitude2,
}) {
  const earthRadiusMeters = 6371000.0;
  final lat1 = latitude1 * math.pi / 180;
  final lat2 = latitude2 * math.pi / 180;
  final deltaLat = (latitude2 - latitude1) * math.pi / 180;
  final deltaLon = (longitude2 - longitude1) * math.pi / 180;
  final a = math.pow(math.sin(deltaLat / 2), 2) +
      math.cos(lat1) * math.cos(lat2) *
      math.pow(math.sin(deltaLon / 2), 2);
  return earthRadiusMeters * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
}

String formatRouteDistance(double meters) {
  if (!meters.isFinite || meters <= 0) return '-';
  if (meters < 1000) return tr('{v} м', {'v': meters.round()});
  final km = meters / 1000;
  return tr('{v} км', {'v': km.toStringAsFixed(km < 100 ? 1 : 0)});
}

String formatRouteDuration(double seconds) {
  if (!seconds.isFinite || seconds <= 0) return '-';
  final totalMinutes = (seconds / 60).round();
  var hours = totalMinutes ~/ 60;
  var minutes = totalMinutes % 60;
  if (minutes == 60) {
    hours++;
    minutes = 0;
  }
  if (hours > 0 && minutes > 0) {
    return tr('{hours} соат {minutes} дақ', {'hours': hours, 'minutes': minutes});
  }
  if (hours > 0) return tr('{hours} соат', {'hours': hours});
  return tr('{minutes} дақ', {'minutes': minutes});
}

/// Parses server timestamps into Tajikistan wall time (UTC+5). Naive
/// timestamps from this app already represent local wall time and stay intact.
DateTime tajikistanLocalDateTime(DateTime value) {
  if (!value.isUtc) return value;
  return DateTime.utc(value.year, value.month, value.day, value.hour,
      value.minute, value.second, value.millisecond, value.microsecond)
      .add(const Duration(hours: 5));
}

/// Whether a trip that leaves at [departure] has already left. Departure times
/// are Tajikistan time, whatever the time zone of the phone is.
bool hasDeparted(DateTime departure, {DateTime? now}) {
  final local = tajikistanLocalDateTime(departure);
  final leaves = DateTime.utc(
    local.year,
    local.month,
    local.day,
    local.hour,
    local.minute,
    local.second,
  );
  return leaves.isBefore(
    tajikistanLocalDateTime((now ?? DateTime.now()).toUtc()),
  );
}

DateTime calculateArrival(DateTime departure, double durationSeconds) {
  return tajikistanLocalDateTime(departure)
      .add(Duration(seconds: durationSeconds.round()));
}

String formatLocalTime(DateTime value) =>
    '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

String formatLocalDateTime(DateTime value) =>
    '${formatLocalTime(value)} ${value.day.toString().padLeft(2, '0')}.${value.month.toString().padLeft(2, '0')}.${value.year}';

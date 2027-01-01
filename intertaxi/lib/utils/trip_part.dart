import 'dart:math' as math;

import 'package:latlong2/latlong.dart';

import '../data/tajik_location_coordinates.dart';
import '../widgets/city_selection_modal.dart';

/// A town on the way and how far along the route it is, in 1/1000.
typedef TripStop = ({String name, int share});

/// As many towns as the server takes for one trip.
const int maxTripStops = 10;

const double _endAreaKm = 8;
const double _longestDetour = 1.2;

String _place(Object? value) =>
    '${value ?? ''}'.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

/// Towns between [from] and [to], in driving order. The driver knows the road
/// and picks the real ones; this only leaves out the towns far off it.
List<TripStop> townsBetween(String? from, String? to) {
  final start = locationCoordinatesFor(from);
  final end = locationCoordinatesFor(to);
  if (start == null || end == null) return const [];
  double km(LatLng a, LatLng b) =>
      const Distance().as(LengthUnit.Meter, a, b) / 1000;

  final straight = km(start, end);
  final towns = <TripStop>[];
  for (final name in tajikCities) {
    final point = locationCoordinatesFor(name);
    if (point == null) continue;
    final before = km(start, point);
    final after = km(point, end);
    if (before < _endAreaKm || after < _endAreaKm) continue;
    if (before + after > straight * _longestDetour) continue;
    if (_isBehind(start, end, point) || _isBehind(end, start, point)) continue;
    final share = (before * 1000 / (before + after)).round();
    towns.add((name: name, share: share.clamp(1, 999)));
  }
  return towns..sort((a, b) => a.share.compareTo(b.share));
}

/// Whether [point] lies the other way when one leaves [start] for [end].
bool _isBehind(LatLng start, LatLng end, LatLng point) {
  final narrow = math.pow(math.cos(start.latitudeInRad), 2);
  return (point.latitude - start.latitude) * (end.latitude - start.latitude) +
          (point.longitude - start.longitude) *
              (end.longitude - start.longitude) *
              narrow <
      0;
}

/// The chosen [names] in driving order, each further along than the last.
List<TripStop> stopsFor(String? from, String? to, Iterable<String> names) {
  final stops = <TripStop>[];
  for (final town in townsBetween(from, to)) {
    if (!names.contains(town.name) || stops.length == maxTripStops) continue;
    final last = stops.isEmpty ? 0 : stops.last.share;
    final share = town.share > last ? town.share : last + 1;
    if (share < 1000) stops.add((name: town.name, share: share));
  }
  return stops;
}

List<TripStop> readTripStops(Object? value) => [
  for (final stop in value is List ? value : const [])
    if (stop is Map && stop['name'] is String && stop['share'] is int)
      (name: stop['name'] as String, share: stop['share'] as int),
];

/// Somoni for one seat on a part of the route. The server counts the same way
/// in `trip_part` (backend/models.py), so both must change together.
int partPrice(int price, int startShare, int endShare) {
  final part = (price * (endShare - startShare) + 500) ~/ 1000;
  final least = price < 5 ? price : 5;
  return part > least ? part : least;
}

/// The server's [trip] as a passenger from [from] to [to] sees it, or null when
/// the driver does not go that way. Somebody who gets in on the way sees their
/// own places, price and time; `route_from` and `route_to` keep the whole ride.
Map<String, dynamic>? tripPart(
  Map<String, dynamic> trip,
  String from,
  String to,
) {
  final points = <TripStop>[
    (name: '${trip['from_location'] ?? ''}', share: 0),
    ...readTripStops(trip['stops']),
    (name: '${trip['to_location'] ?? ''}', share: 1000),
  ];
  TripStop? find(String name) {
    for (final point in points) {
      if (_place(point.name) == _place(name)) return point;
    }
    return null;
  }

  final start = find(from);
  final end = find(to);
  if (start == null || end == null || start.share >= end.share) return null;
  if (start.share == 0 && end.share == 1000) return trip;

  final minutes = int.tryParse('${trip['duration_minutes']}') ?? 0;
  final delay = (minutes * start.share + 500) ~/ 1000;
  final departure = DateTime.tryParse('${trip['departure_time']}');
  return {
    ...trip,
    'from_location': start.name,
    'to_location': end.name,
    'route_from': trip['from_location'],
    'route_to': trip['to_location'],
    'price': partPrice(
      int.tryParse('${trip['price']}') ?? 0,
      start.share,
      end.share,
    ),
    'duration_minutes':
        (minutes * (end.share - start.share) + 500) ~/ 1000,
    if (departure != null)
      'departure_time': departure
          .add(Duration(minutes: delay))
          .toIso8601String(),
  };
}

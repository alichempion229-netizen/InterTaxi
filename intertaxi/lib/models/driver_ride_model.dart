import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'intertaxi_models.dart';
import '../services/api_service.dart';
import '../utils/route_metrics.dart';

/// InterTaxi Driver Ride Model
/// Represents a driver's announced trip with an ordered route (list of stops).
/// The route allows segment matching: a driver "covers" a passenger's
/// origin -> destination if both stops exist on the route in the right order.
class DriverRide {
  final String id;
  final String driverName;
  final String driverPhone;
  final String driverAvatarUrl;
  final double driverRating;
  final int driverRatingCount;
  final bool womenFamilies;
  final int parcelPrice;
  final List<String> takenSeats;
  final int? freeSeats;
  final int? seatTotal;
  final String carBrand;
  final String carModel;
  final String carColor;
  final String carPlate;
  final List<String> carPhotos;
  final List<String> carPhotoThumbs;
  final int availableSeats;
  final DateTime departureTime;
  final int durationMinutes;

  /// The driver's whole route when this ride is only a part of it, else ''.
  final String wholeFrom;
  final String wholeTo;

  /// Ordered stops of the trip. [route.first] = origin, [route.last] = final
  /// destination. Intermediate stops make partial-segment matching possible.
  final List<String> route;

  /// Price per seat (in somoni) for the FULL route.
  final int fullRoutePrice;

  DriverRide({
    required this.id,
    required this.driverName,
    this.driverPhone = '',
    this.driverAvatarUrl = '',
    this.driverRating = 0,
    this.driverRatingCount = 0,
    this.womenFamilies = false,
    this.parcelPrice = 0,
    this.takenSeats = const <String>[],
    this.freeSeats,
    this.seatTotal,
    this.carBrand = '',
    required this.carModel,
    required this.carColor,
    required this.carPlate,
    this.carPhotos = const <String>[],
    this.carPhotoThumbs = const <String>[],
    required this.availableSeats,
    required this.departureTime,
    this.durationMinutes = 0,
    this.wholeFrom = '',
    this.wholeTo = '',
    required this.route,
    required this.fullRoutePrice,
  });

  /// Builds a [DriverRide] from a backend trip JSON map (the exact shape
  /// produced by `Trip.to_dict()` in the Flask backend / socket events).
  ///
  /// The route is the exact pair [from_location, to_location] the driver
  /// announced, so route-based search results map 1:1 to server trips.
  factory DriverRide.fromMap(Map<String, dynamic> map) {
    final from = map['from_location']?.toString() ?? '';
    final to = map['to_location']?.toString() ?? '';
    final departureRaw = map['departure_time']?.toString() ?? '';
    DateTime departure;
    try {
      departure = tajikistanLocalDateTime(DateTime.parse(departureRaw));
    } on FormatException {
      departure = DateTime.now();
    }
    final durationMinutes = _readDurationMinutes(map);
    final carColor = _readCarColor(map);
    if (kDebugMode) {
      // TEMP DEBUG
      debugPrint('[DriverRide.fromMap] car_color=$carColor');
    }
    final carPhotos = _readPhotoUrls(
      map,
      'car_photos',
      const ['car_photo_front', 'car_photo_rear', 'car_photo_side'],
    );
    final carPhotoThumbs = _readPhotoUrls(
      map,
      'car_photo_thumbs',
      const ['car_thumb_front', 'car_thumb_rear', 'car_thumb_side'],
    );
    return DriverRide(
      id: map['id']?.toString() ?? '',
      driverName: map['driver_name']?.toString() ?? '',
      driverPhone: map['driver_phone']?.toString() ?? '',
      driverAvatarUrl: map['driver_avatar_url']?.toString() ?? '',
      driverRating: double.tryParse('${map['driver_rating']}') ?? 0,
      driverRatingCount: int.tryParse('${map['driver_rating_count']}') ?? 0,
      womenFamilies: map['women_families'] == true,
      parcelPrice: int.tryParse('${map['parcel_price']}') ?? 0,
      takenSeats: [
        for (final code in map['taken_seats'] as List? ?? const []) '$code',
      ],
      freeSeats: int.tryParse('${map['free_seats']}'),
      seatTotal: int.tryParse('${map['seat_total']}'),
      carBrand: map['car_brand']?.toString().trim() ?? '',
      carModel: map['car_model']?.toString().trim() ?? '',
      carColor: carColor,
      carPlate: map['car_plate']?.toString() ?? '',
      carPhotos: carPhotos,
      carPhotoThumbs: carPhotoThumbs,
      availableSeats:
          int.tryParse(map['available_seats']?.toString() ?? '') ?? 0,
      departureTime: departure,
      durationMinutes: durationMinutes,
      wholeFrom: map['route_from']?.toString() ?? '',
      wholeTo: map['route_to']?.toString() ?? '',
      route: [from, to],
      fullRoutePrice: int.tryParse(map['price']?.toString() ?? '') ?? 0,
    );
  }

  static String _readCarColor(Map<String, dynamic> map) {
    for (final key in ['car_color', 'carColor', 'color']) {
      final value = map[key]?.toString().trim() ?? '';
      if (value.isEmpty ||
          value == '-' ||
          value == '\u2014' ||
          value == '—' ||
          value.contains('\u0432\u0402') ||
          value.contains('â€”')) {
        continue;
      }
      return value;
    }
    return '';
  }

  static List<String> _readPhotoUrls(
    Map<String, dynamic> map,
    String listKey,
    List<String> separateKeys,
  ) {
    final rawPhotos = map[listKey];
    final photos = rawPhotos is List
        ? rawPhotos
            .take(3)
            .map((photo) => _absolutePhotoUrl(photo?.toString() ?? ''))
            .toList()
        : <String>[];
    final hasSeparatePhotos = separateKeys.any(
      (key) => (map[key]?.toString().trim() ?? '').isNotEmpty,
    );
    if (hasSeparatePhotos) {
      for (var index = 0; index < separateKeys.length; index++) {
        final separatePhoto = _absolutePhotoUrl(
          map[separateKeys[index]]?.toString() ?? '',
        );
        if (index >= photos.length) {
          photos.add(separatePhoto);
        } else if (photos[index].isEmpty) {
          photos[index] = separatePhoto;
        }
      }
    }
    return photos;
  }

  static String _absolutePhotoUrl(String value) {
    final path = value.trim();
    if (path.startsWith('/')) return ApiService.resolvePhotoUrl(path);
    return path;
  }

  static int _readDurationMinutes(Map<String, dynamic> map) {
    final raw = map['duration_minutes'] ?? map['durationMinutes'];
    final numeric = int.tryParse(raw?.toString() ?? '');
    if (numeric != null && numeric > 0) return numeric;

    final label = map['duration']?.toString() ?? '';
    final hours = RegExp(r'(\d+)\s*(?:соат|час|hour)').firstMatch(label);
    final minutes = RegExp(
      r'(\d+)\s*(?:дақиқа|мин|minute)',
    ).firstMatch(label);
    return (int.tryParse(hours?.group(1) ?? '') ?? 0) * 60 +
        (int.tryParse(minutes?.group(1) ?? '') ?? 0);
  }

  /// Serializes back to the backend trip JSON shape so the ride can be
  /// opened in [TripDetailScreen] (which expects the raw server map).
  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'driver_id': driverPhone,
      'driver_name': driverName,
      'driver_phone': driverPhone,
      'driver_avatar_url': driverAvatarUrl,
      'driver_rating': driverRating,
      'driver_rating_count': driverRatingCount,
      'women_families': womenFamilies,
      'parcel_price': parcelPrice,
      'taken_seats': takenSeats,
      'free_seats': freeSeats,
      'seat_total': seatTotal,
      'car_brand': carBrand,
      'car_model': carModel,
      'car_color': carColor,
      'car_plate': carPlate,
      'car_photos': carPhotos,
      'car_photo_thumbs': carPhotoThumbs,
      'from_location': route.isNotEmpty ? route.first : '',
      'to_location': route.length > 1 ? route.last : '',
      if (wholeFrom.isNotEmpty) 'route_from': wholeFrom,
      if (wholeTo.isNotEmpty) 'route_to': wholeTo,
      'price': fullRoutePrice,
      'available_seats': availableSeats,
      'departure_time': departureTime.toIso8601String(),
      'duration_minutes': durationMinutes,
      'status': availableSeats > 0 ? 'active' : 'booked',
      'created_at': '',
    };
  }

  /// True when the driver's route contains BOTH [from] and [to],
  /// and [from] comes before [to] on the route.
  bool coversSegment(String from, String to) {
    final originIdx = route.indexOf(from);
    final destIdx = route.indexOf(to);
    return originIdx != -1 && destIdx != -1 && originIdx < destIdx;
  }

  /// True when the driver goes exactly from [from] to [to] (no detours).
  bool isExactMatch(String from, String to) =>
      wholeFrom.isEmpty && route.first == from && route.last == to;

  /// Price per seat for the requested segment, computed proportionally
  /// to the number of legs the passenger occupies on the driver's route.
  int priceForSegment(String from, String to) {
    final originIdx = route.indexOf(from);
    final destIdx = route.indexOf(to);
    if (originIdx == -1 || destIdx == -1 || destIdx <= originIdx) {
      return fullRoutePrice;
    }
    final totalLegs = route.length - 1;
    final segmentLegs = destIdx - originIdx;
    final proportional = fullRoutePrice * segmentLegs / totalLegs;
    return proportional.round().clamp(5, fullRoutePrice);
  }

  /// Stops the passenger will ride through (including origin & destination).
  List<String> segmentStops(String from, String to) {
    final originIdx = route.indexOf(from);
    final destIdx = route.indexOf(to);
    if (originIdx == -1 || destIdx == -1 || destIdx <= originIdx) {
      return route;
    }
    return route.sublist(originIdx, destIdx + 1);
  }

  /// Human-friendly departure date and time, e.g. "08:45 05.09.2026".
  String get departureLabel {
    final day = departureTime.day.toString().padLeft(2, '0');
    final month = departureTime.month.toString().padLeft(2, '0');
    final h = departureTime.hour.toString().padLeft(2, '0');
    final m = departureTime.minute.toString().padLeft(2, '0');
    return '$h:$m $day.$month.${departureTime.year}';
  }

  /// Human-friendly trip duration based on the canonical minute value.
  String get durationLabel {
    if (durationMinutes <= 0) return '—';
    final hours = durationMinutes ~/ 60;
    final minutes = durationMinutes % 60;
    if (hours == 0) return tr('{minutes} дақиқа', {'minutes': minutes});
    if (minutes == 0) return tr('{hours} соат', {'hours': hours});
    return tr('{hours} соат {minutes} дақиқа', {'hours': hours, 'minutes': minutes});
  }

  /// Minutes until departure (clamped at 0 for "departing now").
  int get minutesUntilDeparture =>
      departureTime.difference(DateTime.now()).inMinutes.clamp(0, 24 * 60);

  /// Human-friendly countdown, e.g. "дар 25 дақиқа".
  String get countdownLabel {
    final minutes = minutesUntilDeparture;
    if (minutes < 1) return tr('ҳозир меравад');
    if (minutes < 60) return tr('дар {minutes} дақиқа', {'minutes': minutes});
    final hours = minutes ~/ 60;
    final rest = minutes % 60;
    return rest == 0
        ? tr('дар {hours} соат', {'hours': hours})
        : tr('дар {hours} соат {rest} дақиқа', {'hours': hours, 'rest': rest});
  }
}

/// Repository that searches REAL driver-posted trips.
///
/// Trips are persisted by the driver flow via [saveOrder] (SharedPreferences
/// key `saved_orders`). This repository reads that real store and returns only
/// drivers who have actually announced a trip covering the requested route.
///
/// Swapping storage for another backend / a REST API only requires
/// replacing the body of [fetchMatchingRides] with the matching network call —
/// the returned type and the UI contract stay unchanged.
class DriverRideRepository {
  DriverRideRepository._();

  /// Reads backend announcements and returns matching rides.
  ///
  /// Fully asynchronous and non-blocking:
  ///  1. [SharedPreferences] is read through the async platform channel.
  ///  2. JSON decoding + filtering + sorting run on a background isolate
  ///     ([compute]) so the UI thread is never busy during a search.
  static Future<List<DriverRide>> fetchMatchingRides({
    required String from,
    required String to,
  }) async {
    final backendTrips = await ApiService.fetchTrips(from: from, to: to);
    final backendRides = backendTrips
        .map(DriverRide.fromMap)
        .where((ride) => ride.availableSeats > 0)
        .toList();
    if (backendTrips.isNotEmpty) return backendRides;

    final prefs = await SharedPreferences.getInstance();
    final rawJson = prefs.getString('saved_orders') ?? '';

    // No real driver data persisted yet в†’ return an empty list immediately.
    // The UI then shows "Ҳоло дар ин масир ронандае нест".
    if (rawJson.isEmpty) return const <DriverRide>[];

    return compute(
      _searchSavedOrders,
      DriverRideSearchRequest(rawJson: rawJson, from: from, to: to),
    );
  }
}

/// Payload passed to the background isolate ([compute] takes a single arg).
class DriverRideSearchRequest {
  final String rawJson;
  final String from;
  final String to;

  const DriverRideSearchRequest({
    required this.rawJson,
    required this.from,
    required this.to,
  });
}

/// Runs on a background isolate: decodes persisted orders, keeps only trips
/// that cover the requested segment, and sorts by departure time.
List<DriverRide> _searchSavedOrders(DriverRideSearchRequest request) {
  final matches = <DriverRide>[];
  if (request.rawJson.isEmpty) return matches;

  final List<dynamic> decoded;
  try {
    decoded = jsonDecode(request.rawJson) as List<dynamic>;
  } catch (_) {
    // Corrupted storage — treat as "no trips" instead of crashing the UI.
    return matches;
  }

  for (final item in decoded) {
    if (item is! Map<String, dynamic>) continue;
    final order = Order.fromJson(item);
    final ride = orderToRide(order);
    if (ride == null) continue;
    if (ride.availableSeats > 0 &&
        ride.coversSegment(request.from, request.to)) {
      matches.add(ride);
    }
  }

  matches.sort((a, b) {
    final aExact = a.isExactMatch(request.from, request.to) ? 0 : 1;
    final bExact = b.isExactMatch(request.from, request.to) ? 0 : 1;
    if (aExact != bExact) return aExact - bExact;
    return a.departureTime.compareTo(b.departureTime);
  });

  return matches;
}

/// Maps a persisted driver announcement to a searchable [DriverRide].
/// Returns null when the announcement is not usable (missing route/price).
DriverRide? orderToRide(Order order) {
  final from = order.fromLocation.trim();
  final to = order.toLocation.trim();
  if (from.isEmpty || to.isEmpty) return null;

  final price =
      int.tryParse(order.price.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
  if (price <= 0) return null;

  final departureRaw = order.departureTime.isNotEmpty
      ? order.departureTime
      : order.createdAt;
  final parsedDeparture = DateTime.tryParse(departureRaw);
  final departure = parsedDeparture == null
      ? DateTime.now()
      : tajikistanLocalDateTime(parsedDeparture);

  final brand = order.carBrand.trim();
  final model = order.carModel.trim();
  final carModel = model.isNotEmpty ? '$brand $model'.trim() : brand;

  return DriverRide(
    id: order.id,
    driverName: order.driverName,
    driverPhone: order.driverPhone,
    carBrand: brand,
    carModel: carModel,
    carColor: order.carColor,
    carPlate: order.carPlate,
    availableSeats: order.seats,
    departureTime: departure,
    durationMinutes: order.durationMinutes > 0
        ? order.durationMinutes
        : (int.tryParse(order.duration) ?? 0),
    route: [from, to],
    fullRoutePrice: price,
  );
}

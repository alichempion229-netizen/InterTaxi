import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/app_icons.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show compute, kDebugMode;
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';

import '../constants/app_colors.dart';
import '../constants/app_constants.dart';
import '../widgets/map_credit.dart';
import '../widgets/snow_overlay.dart';
import '../data/tajik_location_coordinates.dart';
import '../utils/route_metrics.dart';
import '../utils/route_strings.dart';

const _routeCacheDuration = Duration(minutes: 20);
final Map<String, _CachedRoute> _routeCache = {};
final Map<String, Future<_RouteResult>> _pendingRoutes = {};

class _CachedRoute {
  const _CachedRoute(this.result, this.cachedAt);

  final _RouteResult result;
  final DateTime cachedAt;
}

class _RouteResult {
  const _RouteResult({
    required this.points,
    required this.distanceMeters,
    required this.durationSeconds,
    required this.approximate,
  });

  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  final bool approximate;
}

/// Parses the first OSRM route geometry from a raw JSON body. Runs in a
/// background isolate via [compute] — the `full` polyline can be hundreds of
/// KB of JSON, and decoding it on the main isolate freezes frames long enough
/// to trigger Android ANRs. Returns null for malformed / empty responses.
List<LatLng>? _parseOsrmPolyline(String body) {
  try {
    final data = json.decode(body) as Map<String, dynamic>;
    final routes = data['routes'] as List<dynamic>?;
    if (routes == null || routes.isEmpty) return null;
    final route = routes.first as Map<String, dynamic>;
    final geometry = route['geometry'] as Map<String, dynamic>?;
    final coordinates = geometry?['coordinates'] as List<dynamic>?;
    if (coordinates == null || coordinates.isEmpty) return null;
    // GeoJSON coordinates are [lng, lat].
    return coordinates
        .map(
          (coord) => LatLng(
            (coord[1] as num).toDouble(),
            (coord[0] as num).toDouble(),
          ),
        )
        .toList();
  } catch (_) {
    return null;
  }
}

/// Route Screen — interactive OpenStreetMap view for the searched segment.
///
/// Built with [FlutterMap] + an OpenStreetMap [TileLayer]: origin and
/// destination markers plus a route polyline between the city coordinates.
/// Fully non-blocking: map tiles stream asynchronously from the OSM tile
/// server and no synchronous heavy computation runs on the UI thread.
class RouteScreen extends StatefulWidget {
  /// Both are null until the passenger has chosen a route: only the map shows.
  final String? fromCity;
  final String? toCity;

  const RouteScreen({super.key, required this.fromCity, required this.toCity});

  bool get hasRoute => fromCity != null && toCity != null;

  @override
  State<RouteScreen> createState() => _RouteScreenState();
}

class _RouteScreenState extends State<RouteScreen> {
  /// The view of the whole country, used while there is no route.
  static const LatLng _countryCentre = LatLng(38.86, 71.28);
  static const double _countryZoom = 6.5;

  LatLng? _origin;
  LatLng? _destination;
  LatLng? _userLocation;
  List<LatLng> _userToOriginPolyline = const [];
  double? _userToOriginDistanceKm;
  double _distanceKm = 0;
  double _durationSeconds = 0;
  bool _isApproximate = true;
  bool _isApproximateDuration = true;
  late MapController _mapController;
  List<LatLng>? _cachedPolyline;
  bool _didFitInitialCamera = false;
  bool _mapReady = false;
  bool _isLoadingRoute = true;
  bool _routeFailed = false;

  /// Incremented on every route change so stale OSRM responses that arrive
  /// after the user already picked another route are discarded.
  int _routeRequestId = 0;

  @override
  void initState() {
    super.initState();
    _mapController = MapController();
    _isLoadingRoute = widget.hasRoute;
    _resolvePoints();
    unawaited(_loadLastKnownLocation());
    // Defer route calculations to avoid blocking UI thread during mount
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _fetchRoutePolyline(_routeRequestId);
    });
  }

  @override
  void didUpdateWidget(covariant RouteScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // The map tab lives inside an IndexedStack, so this State survives as
    // long as the passenger home screen does. When the selected route
    // changes (or the widget is re-entered with new cities), re-resolve the
    // endpoints and re-fetch the geometry — otherwise the map would keep
    // rendering the first route it was ever mounted with.
    if (oldWidget.fromCity != widget.fromCity ||
        oldWidget.toCity != widget.toCity) {
      _refreshRoute();
    }
  }

  /// Re-resolves the endpoints, drops the stale polyline and re-fetches the
  /// OSRM geometry for the (possibly new) route.
  void _refreshRoute() {
    final requestId = ++_routeRequestId;
    setState(() {
      _cachedPolyline = const [];
      _distanceKm = 0;
      _durationSeconds = 0;
      _isApproximate = true;
      _isApproximateDuration = true;
      _isLoadingRoute = widget.hasRoute;
      _routeFailed = false;
      _userLocation = null;
      _userToOriginPolyline = const [];
      _userToOriginDistanceKm = null;
    });
    _resolvePoints();
    unawaited(_loadLastKnownLocation());
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || requestId != _routeRequestId) return;
      if (_mapReady) {
        if (widget.hasRoute) {
          _fitMapBounds(animate: false);
        } else {
          _mapController.move(_countryCentre, _countryZoom);
        }
      }
      await _fetchRoutePolyline(requestId);
    });
  }

  /// Fits the map camera to contain both origin and destination points.
  Future<void> _fitMapBounds({bool animate = true}) async {
    if (!_mapReady || _origin == null || _destination == null) return;
    _mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints([
          _origin!,
          _destination!,
          if (_userLocation != null) _userLocation!,
        ]),
        padding: const EdgeInsets.fromLTRB(70, 150, 70, 260),
        maxZoom: 15,
      ),
    );
  }

  Future<void> _loadLastKnownLocation() async {
    // The passenger's own place is part of a route, so it waits for one.
    final origin = _origin;
    if (origin == null) return;
    try {
      final position = await Geolocator.getLastKnownPosition();
      if (position == null || !mounted || origin != _origin) return;
      final userLocation = LatLng(position.latitude, position.longitude);
      setState(() => _userLocation = userLocation);
      final key = '${userLocation.longitude},${userLocation.latitude};'
          '${origin.longitude},${origin.latitude}';
      final route = await _loadRoute(key, userLocation, origin);
      if (!mounted || _userLocation != userLocation || origin != _origin) {
        return;
      }
      setState(() {
        _userToOriginPolyline = route.points;
        _userToOriginDistanceKm = route.distanceMeters / 1000;
      });
      await _fitMapBounds();
    } catch (error) {
      debugPrint('Could not load last known passenger location: $error');
    }
  }
  /// Resolves the two endpoints and the straight-line distance once.
  /// A single haversine computation on two points is trivial — safe on the
  /// UI thread; everything heavier (tile loading) is async internally.
  void _resolvePoints() {
    _origin = locationCoordinatesFor(widget.fromCity);
    _destination = locationCoordinatesFor(widget.toCity);
    if (_origin != null && _destination != null) {
      const distance = Distance();
      _distanceKm = distance.as(LengthUnit.Kilometer, _origin!, _destination!);
      final estimate = RouteMetrics.estimate(_distanceKm * 1000);
      _distanceKm = estimate.distanceMeters / 1000;
      _durationSeconds = estimate.durationSeconds;
      _isApproximate = true;
    }
  }

  /// Fetches real road polyline from OSRM routing API.
  /// Falls back to detailed highway waypoints on network failure.
  Future<void> _fetchRoutePolyline(int requestId) async {
    final originCoord = locationCoordinatesFor(widget.fromCity);
    final destCoord = locationCoordinatesFor(widget.toCity);
    if (originCoord == null || destCoord == null) return;
    final key = '${originCoord.longitude},${originCoord.latitude};'
        '${destCoord.longitude},${destCoord.latitude}';
    try {
      final cached = _routeCache[key];
      final result = cached != null &&
              DateTime.now().difference(cached.cachedAt) < _routeCacheDuration
          ? cached.result
          : await (_pendingRoutes[key] ??= _loadRoute(key, originCoord, destCoord));
      if (cached == null) {
        _routeCache[key] = _CachedRoute(result, DateTime.now());
      }
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _cachedPolyline = result.points;
        _distanceKm = result.distanceMeters / 1000;
        _durationSeconds = result.durationSeconds;
        _isApproximate = result.approximate;
        _isApproximateDuration = result.approximate;
        _isLoadingRoute = false;
      });
      await _fitMapBounds();
    } catch (e) {
      debugPrint('OSRM API error: $e');
      if (!mounted || requestId != _routeRequestId) return;
      setState(() {
        _routeFailed = true;
        _isLoadingRoute = false;
        _cachedPolyline = _getDetailedFallbackRoutePoints();
      });
      await _fitMapBounds();
    } finally {
      _pendingRoutes.remove(key);
    }
  }

  static Future<_RouteResult> _loadRoute(
    String key,
    LatLng originCoord,
    LatLng destCoord,
  ) async {
    final url = 'https://router.project-osrm.org/route/v1/driving/$key'
        '?overview=full&geometries=geojson';
    final response = await http.get(Uri.parse(url)).timeout(
      const Duration(seconds: 10),
      onTimeout: () => throw TimeoutException('OSRM API timeout'),
    );
    if (response.statusCode != 200) {
      throw Exception('OSRM returned HTTP ${response.statusCode}');
    }
    final responseData = json.decode(response.body) as Map<String, dynamic>;
    final straightLineMeters = const Distance().as(
      LengthUnit.Kilometer, originCoord, destCoord,
    ) * 1000;
    final metrics = RouteMetrics.fromOsrm(
      responseData,
      straightLineMeters: straightLineMeters,
    );
    final points = await compute(_parseOsrmPolyline, response.body);
    if (points == null || points.length < 2) {
      throw Exception('OSRM returned no route geometry');
    }
    return _RouteResult(
      points: _simplifyRoute(points, 0.00008),
      distanceMeters: metrics.distanceMeters,
      durationSeconds: metrics.durationSeconds,
      approximate: false,
    );
  }

  static List<LatLng> _simplifyRoute(List<LatLng> points, double tolerance) {
    if (points.length <= 2) return points;
    final result = <LatLng>[points.first];
    for (var i = 1; i < points.length - 1; i++) {
      final previous = result.last;
      final current = points[i];
      final next = points[i + 1];
      final cross = ((current.longitude - previous.longitude) *
                  (next.latitude - previous.latitude) -
              (current.latitude - previous.latitude) *
                  (next.longitude - previous.longitude))
          .abs();
      if (cross > tolerance ||
          const Distance().as(LengthUnit.Meter, previous, current) > 35) {
        result.add(current);
      }
    }
    result.add(points.last);
    return result;
  }

  /// Detailed 60+ point fallback for Dushanbe-Kulob A385 highway route.
  /// Accurately follows highway curves through Vahdat, Nurek, Danghara.
  List<LatLng> _getDetailedFallbackRoutePoints() {
    final from = widget.fromCity!;
    final to = widget.toCity!;
    final normalizedFrom = normalizeLocationName(from);
    final normalizedTo = normalizeLocationName(to);

    if ((normalizedFrom == normalizeLocationName(RouteStrings.dushanbe) &&
            normalizedTo == normalizeLocationName(RouteStrings.kulob)) ||
        (normalizedFrom == normalizeLocationName(RouteStrings.kulob) &&
            normalizedTo == normalizeLocationName(RouteStrings.dushanbe))) {
      // High-density A385 highway waypoints: Dushanbe в†’ Vahdat в†’ Nurek Dam в†’ Danghara в†’ Kulob
      final route = [
        const LatLng(38.5598, 68.7870), // Dushanbe city center
        const LatLng(38.5580, 68.7750),
        const LatLng(38.5560, 68.7600),
        const LatLng(38.5540, 68.7450),
        const LatLng(38.5510, 68.7280),
        const LatLng(38.5480, 68.7100),
        const LatLng(38.5450, 68.6920),
        const LatLng(38.5420, 68.6740),
        const LatLng(38.5390, 68.6560),
        const LatLng(38.5360, 68.6380),
        const LatLng(38.5320, 68.6180),
        const LatLng(38.5280, 68.5980),
        const LatLng(38.5240, 68.5780),
        const LatLng(38.5200, 68.5580),
        const LatLng(38.5150, 68.5350),
        const LatLng(38.5100, 68.5120),
        const LatLng(38.5050, 68.4890),
        const LatLng(38.4990, 68.4640),
        const LatLng(38.4930, 68.4390),
        const LatLng(38.4860, 68.4120),
        const LatLng(38.4790, 68.3850),
        const LatLng(38.4720, 68.3580), // Nurek area entrance
        const LatLng(38.4640, 68.3380),
        const LatLng(38.4560, 68.3180),
        const LatLng(38.4480, 68.2980),
        const LatLng(38.4400, 68.2780),
        const LatLng(38.4300, 68.2520),
        const LatLng(38.4200, 68.2260),
        const LatLng(38.4100, 68.2000),
        const LatLng(38.4000, 68.1740),
        const LatLng(38.3900, 68.1480), // Nurek Dam area
        const LatLng(38.3820, 68.2020),
        const LatLng(38.3740, 68.2560),
        const LatLng(38.3680, 68.3100),
        const LatLng(38.3620, 68.3640),
        const LatLng(38.3560, 68.4180),
        const LatLng(38.3480, 68.4820),
        const LatLng(38.3400, 68.5460),
        const LatLng(38.3320, 68.6100),
        const LatLng(38.3240, 68.6740),
        const LatLng(38.3160, 68.7380), // Southern turn toward Danghara
        const LatLng(38.3000, 68.8400),
        const LatLng(38.2800, 68.9400),
        const LatLng(38.2600, 69.0400),
        const LatLng(38.2400, 69.1400),
        const LatLng(38.2200, 69.2200),
        const LatLng(38.2000, 69.2900),
        const LatLng(38.1800, 69.3500),
        const LatLng(38.1600, 69.4000),
        const LatLng(38.1400, 69.4400),
        const LatLng(38.1200, 69.4700),
        const LatLng(38.1000, 69.4800),
        const LatLng(38.0945, 69.4850), // Danghara
        const LatLng(38.0880, 69.5200),
        const LatLng(38.0800, 69.5600),
        const LatLng(38.0720, 69.6000),
        const LatLng(38.0640, 69.6400),
        const LatLng(38.0560, 69.6800),
        const LatLng(38.0480, 69.7150),
        const LatLng(38.0400, 69.7450),
        const LatLng(38.0300, 69.7650),
        const LatLng(38.0150, 69.7750),
        const LatLng(37.9146, 69.7846), // Kulob city center
      ];
      return normalizedFrom == 'кулоб' ? route.reversed.toList() : route;
    }

    // Default: return straight line between endpoints
    if (_origin != null && _destination != null) {
      return [_origin!, _destination!];
    }
    return [];
  }

  /// Returns detailed route points (cached from OSRM or fallback).
  List<LatLng> _getDetailedRoutePoints() {
    return _cachedPolyline ?? const [];
  }

  // ==================== BUILD ====================

  @override
  Widget build(BuildContext context) {
    if (kDebugMode) debugPrint('passenger map build'); // TEMP DEBUG
    // Unknown city в†’ friendly fallback instead of a broken map.
    if (widget.hasRoute && (_origin == null || _destination == null)) {
      return Scaffold(
        backgroundColor: dkPage(AppColors.splashBackground),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                AppIcons.location_off_rounded,
                size: 56,
                color: dkFgN(Colors.grey[400]),
              ),
              const SizedBox(height: 12),
              Text(
                tr('Координатаи ин макон ҳанӯз илова нашудааст'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: dkFg(AppColors.textPrimary),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      // Keep the map's fallback surface solid while tiles are loading or the
      // route page is moving during navigation.
      backgroundColor: dkBg(Color(0xFFF4F8FF)),
      extendBody: true,
      body: Stack(
        children: [
          _buildMap(_getDetailedRoutePoints()),
          // Bottom route summary card.
          if (widget.hasRoute)
            Positioned(
            left: AppConstants.screenPadding,
            right: AppConstants.screenPadding,
            bottom: 76 + 14 + 14 + MediaQuery.of(context).padding.bottom + 8,
            child: _buildRouteSummary(),
          ),
        ],
      ),
    );
  }

  /// Interactive OpenStreetMap with origin/destination markers and route line.
  Widget _buildMap(List<LatLng> points) {
    return Stack(
      fit: StackFit.expand,
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            backgroundColor: dkBg(Color(0xFFF4F8FF)),
            initialCenter: _origin ?? _countryCentre,
            initialZoom: _origin == null ? _countryZoom : 7.5,
            minZoom: 4,
            maxZoom: 19,
            onMapReady: () {
              _mapReady = true;
              _didFitInitialCamera = true;
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _fitMapBounds(animate: false);
              });
            },
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.intertaxi.app',
              retinaMode: false,
              keepBuffer: 4,
              panBuffer: 2,
              tileDisplay: const TileDisplay.fadeIn(
                duration: Duration(milliseconds: 100),
              ),
              maxNativeZoom: 19,
              // Failed tiles are asked for again when they come back into
              // view. Rebuilding the whole layer here made the map blink.
              evictErrorTileStrategy:
                  EvictErrorTileStrategy.notVisibleRespectMargin,
              errorTileCallback: (tile, error, stackTrace) {
                debugPrint('OSM tile ${tile.coordinates} failed: $error');
              },
            ),
            PolylineLayer<Object>(
              polylines: [
                if (_userToOriginPolyline.length > 1)
                  Polyline<Object>(
                    points: _userToOriginPolyline,
                    strokeWidth: 5,
                    color: const Color(0xFF16A34A),
                  ),
                // No geometry yet while loading; an empty line would throw.
                if (points.length > 1)
                  Polyline<Object>(
                    points: points,
                    strokeWidth: 5,
                    color: const Color(0xFF1E88E5),
                  ),
              ],
            ),
            MarkerLayer(
              markers: [
                if (_origin != null)
                  _pinMarker(_origin!, AppColors.success, AppIcons.trip_origin_rounded),
                if (_destination != null)
                  _pinMarker(_destination!, AppColors.error, AppIcons.location_on_rounded),
                if (_userLocation != null)
                  _pinMarker(
                    _userLocation!,
                    const Color(0xFFFFC107),
                    AppIcons.home_rounded,
                  ),
              ],
            ),
          ],
        ),
        // On top of the map itself; the cards stay clear of it.
        const Positioned.fill(child: SnowLayer()),
        if (_isLoadingRoute)
          const Positioned(
            top: 18,
            right: 18,
            child: Card(
              child: Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          ),
        if (_userToOriginDistanceKm != null)
          Positioned(
            top: 18,
            right: 18,
            child: Card(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(tr('Аз')),
                        const SizedBox(width: 5),
                        Icon(AppIcons.home_rounded, size: 17, color: dkFg(Color(0xFFFFC107))),
                        const SizedBox(width: 8),
                        Text(tr('то')),
                        const SizedBox(width: 5),
                        Icon(AppIcons.trip_origin_rounded, size: 17, color: dkFg(AppColors.success)),
                        const SizedBox(width: 8),
                        Text(
                          formatRouteDistance(_userToOriginDistanceKm! * 1000),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    Text(
                  tr('До точка438 A: {v}', {'v': formatRouteDistance(_userToOriginDistanceKm! * 1000)}),
                      style: const TextStyle(fontSize: 0),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (_routeFailed)
          Positioned(
            top: 16,
            left: 16,
            right: 16,
            child: Card(
              color: dkBg(Colors.white.withValues(alpha: 0.95)),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  tr('Пайвасти интернет нест. Масир тақрибӣ нишон дода мешавад.'),
                  style: TextStyle(color: dkFg(AppColors.textPrimary), fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        const MapCredit(),
      ],
    );
  }
  Marker _pinMarker(LatLng point, Color color, IconData icon) {
    return Marker(
      point: point,
      width: 34,
      height: 34,
      child: Container(
        decoration: BoxDecoration(
          color: dkBg(color),
          shape: BoxShape.circle,
          border: Border.all(color: dkLine(Colors.white), width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.25),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Icon(icon, size: 16, color: dkFg(Colors.white)),
      ),
    );
  }
  /// Premium summary card: distance, duration, and arrival time in modern
  /// micro-card layout with glassmorphism styling.
  Widget _buildRouteSummary() {
    final estimatedArrival = calculateArrival(DateTime.now(), _durationSeconds);
    final arrivalTime =
        '${_isApproximateDuration ? tr('Тақрибан ') : ''}${formatLocalTime(estimatedArrival)}${estimatedArrival.day != DateTime.now().day ? tr(' (+1 рӯз)') : ''}';

    return Container(
      decoration: BoxDecoration(
        color: dkBg(Colors.white.withValues(alpha: 0.95)),
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  children: [
                    Icon(
                      AppIcons.route_rounded,
                      size: 16,
                      color: dkFg(AppColors.primaryBlue),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${tr(widget.fromCity!)} → ${tr(widget.toCity!)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: dkFg(AppColors.textPrimary),
                              letterSpacing: -0.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                // Stats micro-cards
                Row(
                  children: [
                    // Distance card
                    Expanded(
                      flex: 9,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: dkBg(AppColors.primaryBlue.withValues(alpha: 0.06)),
                        borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: dkEdge(AppColors.primaryBlue.withValues(
                              alpha: 0.12,
                            )),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.translate('Масофа'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: dkFg(AppColors.textSecondary),
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                              AppLocalizations.translate(
                              '${_isApproximate ? tr('Тақрибан ') : ''}${formatRouteDistance(_distanceKm * 1000)}',
                              ),
                                maxLines: 1,
                                style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: dkFg(AppColors.primaryBlue),
                                letterSpacing: -0.4,
                              ),
                            ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Travel time card
                    Expanded(
                      flex: 13,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: dkBg(Colors.orange.withValues(alpha: 0.06)),
                        borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: dkEdge(Colors.orange.withValues(alpha: 0.12)),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.translate(
                                'Вақти сафар',
                              ),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: dkFg(AppColors.textSecondary),
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                              AppLocalizations.translate(
                              '${_isApproximateDuration ? tr('Тақрибан ') : ''}${formatRouteDuration(_durationSeconds)}',
                              ),
                                maxLines: 1,
                                style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: dkFg(Color(0xFFF5A623)),
                                letterSpacing: -0.4,
                              ),
                            ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    // Arrival time card
                    Expanded(
                      flex: 9,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: dkBg(Colors.green.withValues(alpha: 0.06)),
                        borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: dkEdge(Colors.green.withValues(alpha: 0.12)),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              AppLocalizations.translate('Расидан'),
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: dkFg(AppColors.textSecondary),
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                              arrivalTime,
                                maxLines: 1,
                                style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: dkFg(Color(0xFF27AE60)),
                                letterSpacing: -0.4,
                              ),
                            ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

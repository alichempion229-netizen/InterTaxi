import '../widgets/lost_item.dart';
import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/widgets/user_avatar.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/app_icons.dart';
import 'dart:async';

import 'dart:convert';

import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:flutter/foundation.dart' show compute;

import 'package:flutter_map/flutter_map.dart';

import 'package:flutter_tts/flutter_tts.dart';

import 'package:geolocator/geolocator.dart';

import 'package:latlong2/latlong.dart';

import 'package:http/http.dart' as http;

import '../models/driver_ride_model.dart';

import '../models/intertaxi_models.dart' as models;

import '../services/api_service.dart';

import '../services/socket_service.dart';
import '../utils/app_route.dart';
import '../utils/route_metrics.dart';

import '../widgets/city_selection_modal.dart';
import '../data/tajik_location_coordinates.dart';

import '../widgets/driver_ride_card.dart';
import '../widgets/driver_rating_badge.dart';
import '../widgets/route_alert_button.dart';
import '../widgets/seat_picker.dart';
import '../widgets/parcel_info.dart';
import '../widgets/booking_actions.dart';
import '../widgets/report_user.dart';
import '../widgets/share_trip_button.dart';
import '../services/recent_routes.dart';
import '../services/booking_cache.dart';
import '../utils/ride_day.dart';
import '../services/trip_reminders.dart';
import '../widgets/sos_button.dart';
import '../services/phone_dialer.dart';
import '../widgets/announcement_entry_animation.dart';
import '../widgets/chroma_key_image.dart';

import 'all_ads_screen.dart';

import 'profile_screen.dart';

import 'route_screen.dart';

import 'trip_detail_screen.dart';
import '../widgets/app_bottom_nav.dart';
import '../widgets/animated_tab_body.dart';

/// Center point and zoom level for the Масир map tab, kept as top-level

/// constants so the camera always frames Tajikistan on first paint.

const LatLng kTajikistanCenter = LatLng(38.5598, 68.7870);

const double kTajikistanZoom = 8.0;

/// Result of parsing an OSRM route response in a background isolate.
class _ParsedOsrmRoute {
  final List<LatLng> points;
  final double distanceMeters;
  final double durationSeconds;
  const _ParsedOsrmRoute(
    this.points,
    this.distanceMeters,
    this.durationSeconds,
  );
}

/// Parses the first OSRM route (geometry + distance + duration) from a raw
/// JSON body. Runs in a background isolate via [compute] — the `full`
/// geometry of a long route can be hundreds of KB of JSON, and decoding it
/// on the main isolate freezes frames long enough to trigger Android ANRs.
/// Returns null for malformed / empty responses.
_ParsedOsrmRoute? _parseOsrmRouteResponse(String body) {
  try {
    final data = jsonDecode(body) as Map<String, dynamic>;
    final routes = data['routes'] as List<dynamic>?;
    if (routes == null || routes.isEmpty) return null;
    final route = routes.first as Map<String, dynamic>;
    final geometry = route['geometry'] as Map<String, dynamic>?;
    final coordinates = geometry?['coordinates'] as List<dynamic>?;
    if (coordinates == null || coordinates.isEmpty) return null;
    // GeoJSON coordinates are [lng, lat] — convert to LatLng.
    final points = coordinates
        .map(
          (coordinate) => LatLng(
            ((coordinate as List<dynamic>)[1] as num).toDouble(),
            (coordinate[0] as num).toDouble(),
          ),
        )
        .toList();
    return _ParsedOsrmRoute(
      points,
      (route['distance'] as num?)?.toDouble() ?? 0,
      (route['duration'] as num?)?.toDouble() ?? 0,
    );
  } catch (_) {
    return null;
  }
}

/// InterTaxi Passenger Home Screen

/// Full passenger interface with bottom navigation

class PassengerHomeScreen extends StatefulWidget {
  final String passengerName;

  final String passengerPhone;

  const PassengerHomeScreen({
    super.key,

    required this.passengerName,

    required this.passengerPhone,
  });

  @override
  State<PassengerHomeScreen> createState() => _PassengerHomeScreenState();
}

/// Coordinates of the cities served by InterTaxi, used to place route

/// markers on the Масир (map) tab. Values match the app-wide city list.

/// Cached OSRM route geometry and stats for a city pair.

class _OsrmRoute {
  final List<LatLng> points;

  final double distanceMeters;

  final double durationSeconds;

  final bool isApproximate;

  const _OsrmRoute({
    required this.points,

    required this.distanceMeters,

    required this.durationSeconds,

    this.isApproximate = false,
  });
}

/// Pure route-progress estimator used to evaluate the remaining distance and

/// ETA without executing a large scan during every widget build.

class RouteProgressEstimator {
  static const double _earthRadius = 6371000.0;

  static double _degToRad(double degrees) => degrees * math.pi / 180;

  static double _haversineMeters(LatLng a, LatLng b) {
    final dLat = _degToRad(b.latitude - a.latitude);

    final dLng = _degToRad(b.longitude - a.longitude);

    final lat1 = _degToRad(a.latitude);

    final lat2 = _degToRad(b.latitude);

    final haversine =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);

    return _earthRadius *
        2 *
        math.atan2(math.sqrt(haversine), math.sqrt(1 - haversine));
  }

  static ({double remainingMeters, double remainingSeconds})? estimate({
    required LatLng user,

    required List<LatLng> route,

    required LatLng destination,

    double totalRouteMeters = 0,

    double totalRouteSeconds = 0,

    double routeSnapThreshold = 1500,
  }) {
    if (route.isEmpty) return null;

    var nearestIndex = 0;

    var nearestDistance = double.infinity;

    for (var i = 0; i < route.length; i++) {
      final currentDistance = _haversineMeters(user, route[i]);

      if (currentDistance < nearestDistance) {
        nearestDistance = currentDistance;

        nearestIndex = i;
      }
    }

    if (nearestDistance > routeSnapThreshold) return null;

    var remainingMeters = nearestDistance;

    for (var i = nearestIndex; i < route.length - 1; i++) {
      remainingMeters += _haversineMeters(route[i], route[i + 1]);
    }

    remainingMeters += _haversineMeters(route.last, destination);

    if (remainingMeters <= 0) return null;

    final effectiveTotalMeters = totalRouteMeters > 0
        ? totalRouteMeters
        : remainingMeters;

    final effectiveSpeed = totalRouteSeconds > 0
        ? effectiveTotalMeters / totalRouteSeconds
        : 12.0;

    if (effectiveSpeed <= 0) return null;

    return (
      remainingMeters: remainingMeters,

      remainingSeconds: remainingMeters / effectiveSpeed,
    );
  }
}

class _PassengerHomeScreenState extends State<PassengerHomeScreen> {
  int _currentIndex = 0;

  /// Incremented every time the "Все объявления" tab is re-opened so the
  /// screen is recreated (fresh Key) and reloads the latest driver ads.
  int _adsTabEpoch = 0;

  /// Tabs are mounted lazily: an [IndexedStack] builds ALL of its children
  /// on the first frame even when they are hidden. Building the full map
  /// tab (flutter_map + polyline) together with every other tab in a single
  /// frame blocks the UI thread long enough to trigger Android ANRs
  /// ("Приложение не отвечает"). Each heavy tab is therefore only mounted
  /// the first time the user opens it and stays alive afterwards, so its
  /// state is still preserved between tab switches.
  final Set<int> _mountedTabs = {0};
  Widget? _mapTabWidget;
  String? _mapTabRouteKey;

  bool _isLoading = true;

  /// Controls the OpenStreetMap camera on the Масир tab.

  final MapController _mapController = MapController();

  /// Voice assistant used to announce the ride summary aloud.

  final FlutterTts _flutterTts = FlutterTts();

  /// In-memory cache of fetched OSRM routes, keyed "from->to", so switching

  /// tabs never re-triggers network requests for the same pair.

  final Map<String, _OsrmRoute> _routeGeometryCache = {};

  /// Key of the route currently rendered / being fetched ("from->to").

  String? _activeRouteKey;

  /// Driving geometry (actual road path) of the active route, once fetched.

  List<LatLng> _activeGeometry = const [];

  /// Active route stats from OSRM (meters / seconds).

  double _activeDistance = 0;

  double _activeDuration = 0;

  bool _isApproximateRoute = false;

  /// Ignore stale/irrelevant GPS fixes that are far from the route line.

  static const double _routeSnapThreshold = 1500;

  /// Whether an OSRM route request is currently in flight.

  bool _isLoadingRouteGeometry = false;

  // ==================== LIVE GPS TRACKING STATE ====================

  /// Active GPS position stream subscription (geolocator).

  StreamSubscription<Position>? _positionSubscription;

  /// Latest device GPS fix, rendered as the live user/driver marker.

  Position? _currentPosition;

  /// Cached route-progress values to avoid repeating expensive nearest-point

  /// scans during each widget rebuild. This is recomputed only on GPS updates.

  ({double remainingMeters, double remainingSeconds})? _routeProgress;

  /// Tracks the last progress recomputation timestamp to keep GPS-driven UI

  /// updates under the frame budget.

  DateTime? _lastProgressUpdateAt;

  /// Whether the GPS position stream is active.

  bool _isTracking = false;

  /// Whether the map camera follows the live user position.

  final bool _followUser = true;

  /// Periodically re-fetches server trips for the active search so trips a
  /// driver DELETED disappear from the мусофир results automatically.

  Timer? _refreshTimer;
  StreamSubscription<Map<String, dynamic>>? _bookingDecisionSubscription;
  StreamSubscription<Map<String, dynamic>>? _bookingMessageSubscription;
  StreamSubscription<Map<String, dynamic>>? _tripCompletedSubscription;
  StreamSubscription<Map<String, dynamic>>? _newTripSubscription;
  StreamSubscription<Map<String, dynamic>>? _tripUpdatedSubscription;
  final List<Map<String, dynamic>> _bookingMessages = [];
  final Set<String> _clearedBookingMessageIds = <String>{};
  final Set<String> _reviewPromptBookingIds = <String>{};
  int _unreadBookingMessages = 0;
  int _bookingMessagesLoadGeneration = 0;

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (!mounted) return;
        _connectPassengerSocket();
        _loadPassengerBookingMessages();
      });
    });
    _bookingDecisionSubscription = SocketService.instance.onBookingDecision
        .listen((message) {
          if (message['passenger_phone']?.toString() != widget.passengerPhone ||
              !mounted) {
            return;
          }
          setState(() => _addBookingMessage(message, unread: true));
        });
    _bookingMessageSubscription = SocketService.instance.onBookingMessage.listen((message) {
      if (message['passenger_phone']?.toString() != widget.passengerPhone || !mounted) return;
      setState(() => _addBookingMessage(message, unread: true));
    });
    _tripCompletedSubscription = SocketService.instance.onTripCompleted.listen(
      _handleTripCompleted,
    );
    // Driver announcements are broadcast immediately by the backend. Refresh
    // an already-open search as soon as that event arrives instead of waiting
    // for the periodic REST refresh below.
    _newTripSubscription = SocketService.instance.onNewTrip.listen((_) {
      _silentRefreshResults();
    });
    _tripUpdatedSubscription = SocketService.instance.onTripUpdated.listen((_) {
      _silentRefreshResults();
    });

    // Keep an open results list in sync with the server: when any driver
    // deletes an announcement it disappears here without the user having to
    // re-search manually.

    _refreshTimer = Timer.periodic(const Duration(seconds: 12), (_) {
      _silentRefreshResults();
    });

    // Keep startup independent from map/network work. Route geometry is
    // loaded when the user opens the map tab, so a slow routing service cannot
    // block the passenger home screen or trigger an Android ANR.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _mountedTabs.add(2);
        });
      }
    });
  }

  Future<void> _connectPassengerSocket() async {
    await SocketService.instance.connect(
      userId: widget.passengerPhone,
      role: 'passenger',
    );
  }

  Future<void> _loadPassengerBookingMessages() async {
    final loadGeneration = _bookingMessagesLoadGeneration;
    final messages = await ApiService.fetchPassengerBookingsOrNull(
      widget.passengerPhone,
    );
    if (!mounted || loadGeneration != _bookingMessagesLoadGeneration) return;
    if (messages == null) {
      await _showSavedBookings(loadGeneration);
      return;
    }
    if (messages.isEmpty) {
      unawaited(BookingCache.save(widget.passengerPhone, const []));
    }
    setState(() {
      // What the phone had saved may be gone from the server.
      if (_offlineBookings) _bookingMessages.clear();
      _offlineBookings = false;
      for (final message in messages.reversed) {
        _addBookingMessage(message);
      }
    });
    for (final message in messages) {
      if (message['status']?.toString() == 'approved' &&
          message['trip_status']?.toString() == 'completed' &&
          message['review_submitted'] != true) {
        await _handleTripCompleted({'booking_id': message['id']});
      }
    }
  }

  Future<void> _showSavedBookings(int loadGeneration) async {
    final saved = await BookingCache.load(widget.passengerPhone);
    if (!mounted || loadGeneration != _bookingMessagesLoadGeneration) return;
    // Bookings already on the screen are newer than the saved ones.
    if (saved.isEmpty || _bookingMessages.isNotEmpty) return;
    setState(() {
      _offlineBookings = true;
      _bookingMessages.addAll(saved);
    });
  }

  /// Only an accepted seat on a trip still ahead is reminded of.
  void _syncReminder(Map<String, dynamic> booking) {
    final id = booking['id']?.toString();
    final status = booking['status']?.toString();
    // Some live updates carry only part of a booking.
    if (id == null || status == null) return;
    final off =
        status != 'approved' ||
        booking['trip_status'] == 'completed' ||
        booking['no_show'] == true ||
        isParcel(booking);
    final departure = booking['departure_time']?.toString() ?? '';
    if (!off && departure.isEmpty) return;
    unawaited(
      TripReminders.put(
        'passenger',
        id,
        off
            ? null
            : (
                from: booking['from_location']?.toString() ?? '',
                to: booking['to_location']?.toString() ?? '',
                departure: departure,
              ),
      ),
    );
  }

  void _addBookingMessage(Map<String, dynamic> message, {bool unread = false}) {
    final id = message['id']?.toString();
    // Before the check below: a cleared message is still a real booking.
    _syncReminder(message);
    if (id != null && _clearedBookingMessageIds.contains(id)) return;
    final index = _bookingMessages.indexWhere(
      (item) => item['id']?.toString() == id,
    );
    if (index >= 0) {
      _bookingMessages[index] = message;
    } else {
      _bookingMessages.insert(0, message);
    }
    unawaited(
      BookingCache.save(widget.passengerPhone, List.of(_bookingMessages)),
    );
    if (unread && message['decision_message']?.toString().isNotEmpty == true) {
      _unreadBookingMessages++;
      final text = tr(message['decision_message']!.toString());
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text), duration: const Duration(seconds: 6)),
      );
    }
  }

  Future<void> _handleTripCompleted(Map<String, dynamic> message) async {
    if (!mounted) return;
    final bookingId = message['booking_id']?.toString() ?? '';
    if (bookingId.isEmpty || _clearedBookingMessageIds.contains(bookingId)) {
      return;
    }
    final booking = _bookingMessages.firstWhere(
      (item) => item['id']?.toString() == bookingId,
      orElse: () => <String, dynamic>{},
    );
    if (booking.isEmpty) {
      unawaited(_loadPassengerBookingMessages());
      return;
    }
    if (booking['status']?.toString() != 'approved' ||
        isParcel(booking) ||
        !_reviewPromptBookingIds.add(bookingId)) {
      return;
    }

    final textController = TextEditingController();
    var rating = 5;
    final submitted = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text(tr('Назари худро гузоред')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(tr('Сафар ва ронандаро баҳо диҳед')),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(
                  5,
                  (index) => IconButton(
                    onPressed: () => setDialogState(() => rating = index + 1),
                    icon: Icon(
                      index < rating ? AppIcons.star : AppIcons.star_border,
                      color: dkFg(Colors.amber),
                    ),
                  ),
                ),
              ),
              TextField(
                controller: textController,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: tr('Назари шумо'),
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Баъдтар')),
            ),
            ElevatedButton(
              onPressed: () async {
                final result = await ApiService.submitReview(
                  bookingId: bookingId,
                  passengerPhone: widget.passengerPhone,
                  rating: rating,
                  text: textController.text.trim(),
                );
                if (!dialogContext.mounted) return;
                if (result['ok'] == true) {
                  Navigator.pop(dialogContext, true);
                } else {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    SnackBar(
                      content: Text(result['error']?.toString() ?? tr('Хато')),
                    ),
                  );
                }
              },
              child: Text(tr('Фиристодан')),
            ),
          ],
        ),
      ),
    );
    textController.dispose();
    if (submitted == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Ташаккур барои фикратон')),
        ),
      );
    }
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _refreshTimer = null;

    _positionSubscription?.cancel();
    _bookingDecisionSubscription?.cancel();
    _bookingMessageSubscription?.cancel();
    _tripCompletedSubscription?.cancel();
    _newTripSubscription?.cancel();
    _tripUpdatedSubscription?.cancel();

    _flutterTts.stop();

    SocketService.instance.disconnect();

    // Tear down every piece of in-memory session state so that re-entering
    // the passenger section always starts from a clean slate (no stale
    // route cache, no previous search results, no leftover route selection).
    _routeGeometryCache.clear();

    _activeRouteKey = null;

    _activeGeometry = const [];

    _activeDistance = 0;

    _activeDuration = 0;

    _routeProgress = null;

    _currentPosition = null;

    _isTracking = false;

    _hasSearched = false;

    _searchError = false;

    _searchResults = [];

    super.dispose();
  }

  // ==================== ROUTE SEARCH STATE ====================

  String? _fromCity;

  String? _toCity;

  bool _isSearching = false;

  bool _hasSearched = false;

  bool _searchError = false;

  List<DriverRide> _searchResults = [];
  bool _womenFamiliesOnly = false;

  RideDay _rideDay = RideDay.all;

  /// True while the messages come from the phone, not the server.
  bool _offlineBookings = false;

  List<DriverRide> get _shownResults {
    final now = DateTime.now();
    return _searchResults
        .where(
          (ride) =>
              (!_womenFamiliesOnly || ride.womenFamilies) &&
              _rideDay.includes(ride.departureTime, now),
        )
        .toList();
  }

  int _searchRequestId = 0;

  static const Duration _minimumSearchSkeletonDuration = Duration(
    milliseconds: 350,
  );

  @override
  Widget build(BuildContext context) {
    // While loading, show lightweight skeleton UI to prevent ANR

    if (_isLoading && _currentIndex != 2) {
      return Scaffold(
        backgroundColor: dkPage(Color(0xFFF4F8FF)),
        extendBody: true,

        body: Stack(
          fit: StackFit.expand,
          children: [
            Positioned.fill(
              child: Image.asset(dkAsset('assets/background.png'), fit: BoxFit.cover),
            ),
            const Positioned.fill(child: SnowLayer()),
          Positioned.fill(
            child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(24, 24, 24,
                      76 + 14 + MediaQuery.of(context).padding.bottom + 12),

                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,

                    children: [
                      const SizedBox(height: 16),

                      // Quick skeleton greeting
                      Container(
                        height: 40,

                        width: 200,

                        decoration: BoxDecoration(
                          color: dkBgN(Colors.grey[200]),

                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),

                      const SizedBox(height: 32),

                      // Skeleton search card
                      Container(
                        width: double.infinity,

                        height: 280,

                        decoration: BoxDecoration(
                          color: dkBgN(Colors.grey[200]),

                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ],
                  ),
                ),
            ),
            Positioned(left: 0, right: 0, bottom: 0, child: _buildBottomNavigation()),
          ],
        ),
      );
    }

    // Full UI once loading completes

    return Scaffold(
      backgroundColor: dkPage(Color(0xFFF4F8FF)),
      extendBody: true,

      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(dkAsset('assets/background.png'), fit: BoxFit.cover),
          ),
          const Positioned.fill(child: SnowLayer()),
          Positioned.fill(
            child: AnimatedTabBody(
                    index: _currentIndex,
                    duration: const Duration(milliseconds: 280),

                children: [
                  _buildHomeTab(),

                  // Heavy tabs are mounted on first visit only (see
                  // _mountedTabs) so the first frame stays lightweight.
                  _mountedTabs.contains(1)
                      ? _buildAdsTab()
                      : const SizedBox.shrink(),

                  _mountedTabs.contains(2)
                      ? _buildMapTab()
                      : const SizedBox.shrink(),

                  _mountedTabs.contains(3)
                      ? _buildMessagesTab()
                      : const SizedBox.shrink(),

                  _mountedTabs.contains(4)
                      ? _buildProfileTab()
                      : const SizedBox.shrink(),
                ],
              ),
          ),
          Positioned(left: 0, right: 0, bottom: 0, child: _buildBottomNavigation()),
        ],
      ),
    );
  }

  // ==================== HOME TAB ====================

  Widget _buildHomeTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),

      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,

        children: [
          if (_unreadBookingMessages > 0) _buildUnreadBookingBanner(),
          const SizedBox(height: 8),
          // Premium compact search card — inspired by the profile header:

          // gradient with decorative circles, frosted location strip and a

          // single inline search button. No car icon, no redundant title.
          Container(
            width: double.infinity,

            padding: const EdgeInsets.all(18),

            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),

              gradient: LinearGradient(
                begin: Alignment.topLeft,

                end: Alignment.bottomRight,

                colors: [
                  dkCard(Color(0xFF0052CC)),

                  dkCard(Color(0xFF0066FF)),

                  dkCard(Color(0xFF4D94FF)),
                ],
              ),

              boxShadow: [
                BoxShadow(
                  color: dkShadow(const Color(0xFF0066FF)).withValues(alpha: 0.30),

                  blurRadius: 20,

                  offset: const Offset(0, 8),
                ),
              ],
            ),

            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),

              child: Stack(
                children: [
                  // Decorative translucent circles for depth
                  Positioned(
                    top: -40,

                    right: -30,

                    child: Container(
                      width: 120,

                      height: 120,

                      decoration: BoxDecoration(
                        shape: BoxShape.circle,

                        color: dkBg(Colors.white.withValues(alpha: 0.08)),
                      ),
                    ),
                  ),

                  Positioned(
                    bottom: -50,

                    right: 40,

                    child: Container(
                      width: 100,

                      height: 100,

                      decoration: BoxDecoration(
                        shape: BoxShape.circle,

                        color: dkBg(Colors.white.withValues(alpha: 0.06)),
                      ),
                    ),
                  ),
                  // Actual content
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Frosted location strip: from → to
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: dkBg(Colors.white.withValues(alpha: 0.15)),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: dkEdge(Colors.white24)),
                        ),
                        child: Column(
                          children: [
                            _buildLocationRow(
                              icon: AppIcons.trip_origin_rounded,
                              color: Colors.greenAccent,
                              label: tr('Аз куҷо меравед?'),
                              selectedValue: _fromCity,
                              onTap: () => _showCityPicker(isFrom: true),
                            ),
                            Padding(
                              padding: const EdgeInsets.only(left: 9),
                              child: SizedBox(
                                height: 22,
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Container(
                                    width: 2,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(2),
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [dkCard(Colors.white38), dkCard(Colors.white)],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            _buildLocationRow(
                              icon: AppIcons.location_on_rounded,
                              color: Colors.redAccent,
                              label: tr('Ба куҷо рафтан мехоҳед?'),
                              selectedValue: _toCity,
                              onTap: () => _showCityPicker(isFrom: false),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      // Compact search button — same blue panel, no car icon,
                      // no "Ҷустуҷӯи мошин" label above it.
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final buttonWidth = constraints.maxWidth - 54;
                          return Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              AnimatedContainer(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeInOutCubic,
                                width: _isSearching ? 46 : buttonWidth,
                                height: 46,
                                child: SizedBox.expand(
                                  child: ElevatedButton(
                                  onPressed:
                                      _isSearching ? null : _handleSearch,
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: dkAccent(Colors.white),
                                    foregroundColor: dkOn(Color(0xFF0052CC)),
                                    disabledBackgroundColor: dkAccent(Colors.white
                                        .withValues(alpha: 0.7)),
                                    disabledForegroundColor: dkOn(const Color(
                                      0xFF0052CC,
                                    ).withValues(alpha: 0.5)),
                                    elevation: 0,
                                    padding: EdgeInsets.zero,
                                    minimumSize: Size.zero,
                                    fixedSize: null,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(23),
                                    ),
                                  ),
                                  child: ClipRect(
                                    child: AnimatedSwitcher(
                                      duration:
                                          const Duration(milliseconds: 150),
                                      transitionBuilder: (child, animation) =>
                                          FadeTransition(
                                        opacity: animation,
                                        child: child,
                                      ),
                                      child: _isSearching
                                          ? SizedBox(
                                              key: ValueKey(
                                                'search-button-spinner',
                                              ),
                                              width: 26,
                                              height: 26,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 3,
                                                color: dkOn(Color(0xFF0066FF)),
                                                backgroundColor: dkAccent(Color(
                                                  0x330066FF,
                                                )),
                                              ),
                                            )
                                          : FittedBox(
                                              key: const ValueKey(
                                                'search-button-label',
                                              ),
                                              fit: BoxFit.scaleDown,
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                mainAxisAlignment:
                                                    MainAxisAlignment.center,
                                                children: [
                                                  const Icon(
                                                    AppIcons.search_rounded,
                                                    size: 20,
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    tr('Ҷустуҷүи сафар'),
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      fontSize: 15,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                    ),
                                  ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                width: 46,
                                height: 46,
                                decoration: BoxDecoration(
                                  color: dkBg(Colors.white.withValues(alpha: 0.16)),
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: dkEdge(Colors.white.withValues(alpha: 0.4)),
                                  ),
                                ),
                                child: IconButton(
                                  tooltip: tr('Иваз кардани шаҳрҳо'),
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints.tightFor(
                                    width: 46,
                                    height: 46,
                                  ),
                                  padding: EdgeInsets.zero,
                                  onPressed: () => setState(() {
                                    final from = _fromCity;
                                    _fromCity = _toCity;
                                    _toCity = from;
                                  }),
                                  icon: Icon(
                                    AppIcons.swap_vert_rounded,
                                    size: 22,
                                    color: dkFg(Colors.white),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 20),

          // Search results (driver list) — rendered below the search card
          _buildSearchResultsSection(),
        ],
      ),
    );
  }

  Widget _buildUnreadBookingBanner() {
    return GestureDetector(
      onTap: () {
        setState(() {
          _currentIndex = 3;
          _mountedTabs.add(3);
          _unreadBookingMessages = 0;
        });
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [dkCard(Color(0xFF0B5CFF)), dkCard(Color(0xFF2D8CFF))],
          ),
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: dkShadow(const Color(0xFF0B5CFF)).withValues(alpha: 0.22),
              blurRadius: 16,
              offset: const Offset(0, 7),
            ),
          ],
        ),
        child: Row(
          children: [
            Icon(
              AppIcons.notifications_active_rounded,
              color: dkFg(Colors.white),
              size: 28,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Паёми нав аз ронанда омад'),
                style: TextStyle(
                  color: dkFg(Colors.white),
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
            Icon(
              AppIcons.arrow_forward_ios_rounded,
              color: dkFg(Colors.white70),
              size: 16,
            ),
          ],
        ),
      ),
    );
  }

  // ==================== MAP TAB (МАСИР) ====================

  /// True when both route ends are selected and known on the map.

  bool get _hasRoutePoints =>
      locationCoordinatesFor(_fromCity) != null &&
      locationCoordinatesFor(_toCity) != null;

  /// The two route endpoints used for the map polyline.

  List<LatLng> get _routePoints {
    final from = locationCoordinatesFor(_fromCity);
    final to = locationCoordinatesFor(_toCity);
    if (from == null || to == null) return const [];
    return [from, to];
  }

  // ==================== LIVE GPS TRACKING ====================

  /// Starts streaming the device GPS position (requesting permission if

  /// needed) so the user marker, remaining stats and camera stay live.

  Future<void> _startLocationTracking() async {
    if (_isTracking || _positionSubscription != null) return;

    // Wrap entire operation in timeout to prevent any GPS hang from freezing the UI

    try {
      await _initializeGpsWithTimeout();
    } catch (_) {
      // Any error or timeout — silently ignore and let stream below deliver updates
    }

    _positionSubscription =
        Geolocator.getPositionStream(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.high,

            distanceFilter: 10,
          ),
        ).listen(
          _onPositionUpdate,

          onError: (error) {
            // GPS stream error — silently ignore and continue.

            if (!mounted) return;

            // Position updates will resume when GPS is available again.
          },
        );
  }

  /// Initializes GPS with strict timeout to prevent UI hangs.

  Future<void> _initializeGpsWithTimeout() async {
    await Future.delayed(Duration.zero); // Yield to event loop

    var permission = await Geolocator.checkPermission().timeout(
      const Duration(seconds: 3),

      onTimeout: () => LocationPermission.denied,
    );

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission().timeout(
        const Duration(seconds: 5),

        onTimeout: () => LocationPermission.denied,
      );
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      return;
    }

    // Initial fix so the marker appears immediately.

    try {
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      ).timeout(const Duration(seconds: 8));

      if (!mounted) return;

      setState(() {
        _currentPosition = position;

        _isTracking = true;
      });

      _followUserOnMap(position);
    } catch (_) {
      // Position unavailable or timeout — the stream below will still deliver.
    }
  }

  /// Handles each live GPS update: moves the user marker, follows the

  /// camera and recomputes remaining distance / time / arrival without doing

  /// route scanning in the widget build path.

  void _onPositionUpdate(Position position) {
    if (!mounted) return;

    _currentPosition = position;

    if (_followUser) _followUserOnMap(position);

    final now = DateTime.now();

    final shouldRefresh =
        _lastProgressUpdateAt == null ||
        now.difference(_lastProgressUpdateAt!) >=
            const Duration(milliseconds: 250);

    if (!shouldRefresh) return;

    _lastProgressUpdateAt = now;

    final route = _activeGeometry.isNotEmpty ? _activeGeometry : _routePoints;

    if (!_hasRoutePoints || route.isEmpty) {
      setState(() => _routeProgress = null);

      return;
    }

    final progress = RouteProgressEstimator.estimate(
      user: LatLng(position.latitude, position.longitude),

      route: route,

      destination: locationCoordinatesFor(_toCity)!,

      totalRouteMeters: _activeDistance,

      totalRouteSeconds: _activeDuration,
    );

    setState(() => _routeProgress = progress);
  }

  /// Keeps the map camera centered on the user without changing zoom.

  void _followUserOnMap(Position position) {
    _mapController.move(
      LatLng(position.latitude, position.longitude),

      _mapController.camera.zoom,
    );
  }

  /// Speaks a short route summary using the system TTS engine.

  Future<void> _speakTripSummary() async {
    if (_fromCity == null || _toCity == null) return;

    final origin = _fromCity!;

    final destination = _toCity!;

    final totalDistanceKm = _activeDistance > 0 ? _activeDistance / 1000 : 0.0;

    final totalMinutes = _activeDuration > 0
        ? (_activeDuration / 60).round()
        : 0;

    final hours = totalMinutes ~/ 60;

    final minutes = totalMinutes % 60;

    String distanceText;

    if (totalDistanceKm >= 1) {
      distanceText = totalDistanceKm.toStringAsFixed(
        totalDistanceKm < 10 ? 1 : 0,
      );
    } else {
      distanceText = '${_activeDistance.round()}';
    }

    final durationText = hours > 0 && minutes > 0
        ? tr('{hours} соат {minutes} дақиқа', {'hours': hours, 'minutes': minutes})
        : hours > 0
        ? tr('{hours} соат', {'hours': hours})
        : minutes > 0
        ? tr('{minutes} дақиқа', {'minutes': minutes})
        : tr('0 дақиқа');

    final speech =
        tr('Салом! Хуш омадед ба барномаи InterTaxi. Шумо аз {origin} ба {destination} меравед. Масофаи умумӣ {distanceText} километр буда, вақти сафар тахминан {durationText} ро ташкил медиҳад. Сафари хуш!', {'origin': origin, 'destination': destination, 'distanceText': distanceText, 'durationText': durationText});

    try {
      await _flutterTts.setLanguage('tg-TJ');

      await _flutterTts.setSpeechRate(0.45);

      await _flutterTts.setVolume(1.0);

      await _flutterTts.setPitch(1.0);

      await _flutterTts.speak(speech);
    } catch (_) {
      // Ignore TTS engine incompatibility; the UI should remain responsive.
    }
  }

  /// Great-circle distance between two points, in meters.

  double _haversineMeters(LatLng a, LatLng b) {
    const earthRadius = 6371000.0;

    final dLat = _degToRad(b.latitude - a.latitude);

    final dLng = _degToRad(b.longitude - a.longitude);

    final lat1 = _degToRad(a.latitude);

    final lat2 = _degToRad(b.latitude);

    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);

    return earthRadius * 2 * math.atan2(math.sqrt(h), math.sqrt(1 - h));
  }

  double _degToRad(double degrees) => degrees * math.pi / 180;

  /// Remaining distance/time to the destination from the live position,

  /// measured along the route polyline. Returns null while tracking has no

  /// GPS fix yet or no route is active.

  ({double remainingMeters, double remainingSeconds})? _computeRemaining() {
    final position = _currentPosition;

    if (position == null || !_hasRoutePoints) return null;

    final path = _activeGeometry.isNotEmpty ? _activeGeometry : _routePoints;

    final destination = locationCoordinatesFor(_toCity)!;

    return RouteProgressEstimator.estimate(
      user: LatLng(position.latitude, position.longitude),

      route: path,

      destination: destination,

      totalRouteMeters: _activeDistance,

      totalRouteSeconds: _activeDuration,

      routeSnapThreshold: _routeSnapThreshold,
    );
  }

  /// Fits the map camera on the active route — the full road geometry when

  /// it has been fetched, otherwise the two endpoints. Scheduled after the

  /// frame so the map is laid out with its final size.

  void _focusMapOnRoute() {
    final coords = <LatLng>[
      ...(_activeGeometry.isNotEmpty
          ? _activeGeometry
          : <LatLng>[
              if (_fromCity != null && locationCoordinatesFor(_fromCity) != null)
                locationCoordinatesFor(_fromCity)!,

              if (_toCity != null && locationCoordinatesFor(_toCity) != null)
                locationCoordinatesFor(_toCity)!,
            ]),
    ];

    if (coords.isEmpty) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      _mapController.fitCamera(
        CameraFit.coordinates(
          coordinates: coords,

          padding: const EdgeInsets.all(80),
        ),
      );
    });
  }

  /// Fetches the real driving route geometry from the free OSRM public

  /// routing API and caches it in memory per city pair, so switching tabs

  /// never re-triggers the network request. Falls back to a straight line

  /// between the cities while loading / if the request fails.

  Future<void> _loadDrivingRoute() async {
    if (!_hasRoutePoints) {
      if (_fromCity != null && _toCity != null && mounted) {
        setState(() {
          _activeGeometry = const [];
          _activeDistance = 0;
          _activeDuration = 0;
          _isLoadingRouteGeometry = false;
          _activeRouteKey = null;
          _routeProgress = null;
        });
      }
      return;
    }

    final key = '$_fromCity->$_toCity';

    // Already rendered for this pair, or a request is already in flight.

    if (_activeRouteKey == key && _activeGeometry.isNotEmpty) return;

    if (_isLoadingRouteGeometry) return;

    // Serve instantly from the in-memory cache.

    final cached = _routeGeometryCache[key];

    if (cached != null) {
      setState(() {
        _activeRouteKey = key;

        _activeGeometry = cached.points;

        _activeDistance = cached.distanceMeters;

        _activeDuration = cached.durationSeconds;

        _isApproximateRoute = cached.isApproximate;

        _isLoadingRouteGeometry = false;
      });

      _focusMapOnRoute();

      return;
    }

    setState(() {
      _activeRouteKey = key;

      _activeGeometry = const [];

      _activeDistance = 0;

      _activeDuration = 0;

      _isApproximateRoute = false;

      _isLoadingRouteGeometry = true;
    });

    final start = locationCoordinatesFor(_fromCity)!;

    final end = locationCoordinatesFor(_toCity)!;

    final url = Uri.parse(
      'https://router.project-osrm.org/route/v1/driving/'
      '${start.longitude},${start.latitude};'
      '${end.longitude},${end.latitude}'
      '?overview=full&geometries=geojson',
    );

    try {
      final response = await http.get(url).timeout(const Duration(seconds: 10));

      if (!mounted) return;

      // Parse OFF the UI thread (see [_parseOsrmRouteResponse]).

      final parsed = response.statusCode == 200
          ? await compute(_parseOsrmRouteResponse, response.body)
          : null;

      if (!mounted) return;

      if (parsed != null &&
          parsed.distanceMeters > 0 &&
          parsed.durationSeconds > 0) {
        final straightLineMeters = const Distance().as(
          LengthUnit.Kilometer, start, end,
        ) * 1000;
        final roadDistanceMeters = math.max(
          parsed.distanceMeters, straightLineMeters,
        ).toDouble();
        _routeGeometryCache[key] = _OsrmRoute(
          points: parsed.points,

          distanceMeters: roadDistanceMeters,

          durationSeconds: parsed.durationSeconds,
        );

        setState(() {
          _activeGeometry = parsed.points;

          _activeDistance = roadDistanceMeters;

          _activeDuration = parsed.durationSeconds;

          _isApproximateRoute = false;

          _isLoadingRouteGeometry = false;

          _routeProgress = RouteProgressEstimator.estimate(
            user: _currentPosition == null
                ? const LatLng(38.5598, 68.7870)
                : LatLng(
                    _currentPosition!.latitude,

                    _currentPosition!.longitude,
                  ),

            route: parsed.points,

            destination: locationCoordinatesFor(_toCity)!,

            totalRouteMeters: roadDistanceMeters,

            totalRouteSeconds: parsed.durationSeconds,

            routeSnapThreshold: _routeSnapThreshold,
          );
        });

        _focusMapOnRoute();

        return;
      }

      _useApproximateRoute(key, start, end);
    } catch (_) {
      if (!mounted) return;
      _useApproximateRoute(key, start, end);
    }
  }

  void _useApproximateRoute(String key, LatLng start, LatLng end) {
    final metrics = RouteMetrics.estimate(
      const Distance().as(LengthUnit.Kilometer, start, end) * 1000,
    );
    final distanceMeters = metrics.distanceMeters;
    final durationSeconds = metrics.durationSeconds;
    final route = _OsrmRoute(
      points: [start, end],
      distanceMeters: distanceMeters,
      durationSeconds: durationSeconds,
      isApproximate: true,
    );
    _routeGeometryCache[key] = route;
    setState(() {
      _activeRouteKey = key;
      _activeGeometry = route.points;
      _activeDistance = distanceMeters;
      _activeDuration = durationSeconds;
      _isApproximateRoute = true;
      _isLoadingRouteGeometry = false;
      _routeProgress = null;
    });
    _focusMapOnRoute();
  }
  /// The Масир tab: displays the premium RouteScreen with selected route

  /// (fromCity → toCity) showing interactive map, markers, and route summary.

  Widget _buildMapTab() {
    // Until both ends are chosen the tab is a plain map.
    final chosen = _fromCity != null && _toCity != null;

    final fromCity = chosen ? _fromCity : null;

    final toCity = chosen ? _toCity : null;

    final routeKey = '$fromCity->$toCity';
    if (_mapTabWidget == null || _mapTabRouteKey != routeKey) {
      _mapTabRouteKey = routeKey;
      _mapTabWidget = RouteScreen(fromCity: fromCity, toCity: toCity);
    }
    return _mapTabWidget!;
  }

  /// Route markers drawn on the map: green = origin, red = destination.

  List<Marker> _buildRouteMarkers() {
    final markers = <Marker>[];

    if (_fromCity != null && locationCoordinatesFor(_fromCity) != null) {
      markers.add(
        Marker(
          point: locationCoordinatesFor(_fromCity)!,

          width: 44,

          height: 44,

          child: Container(
            decoration: BoxDecoration(
              color: dkBg(Colors.green),

              shape: BoxShape.circle,

              border: Border.all(color: dkLine(Colors.white), width: 3),

              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),

                  blurRadius: 6,

                  offset: const Offset(0, 2),
                ),
              ],
            ),

            child: Icon(
              AppIcons.trip_origin_rounded,

              size: 20,

              color: dkFg(Colors.white),
            ),
          ),
        ),
      );
    }

    if (_toCity != null && locationCoordinatesFor(_toCity) != null) {
      markers.add(
        Marker(
          point: locationCoordinatesFor(_toCity)!,

          width: 44,

          height: 44,

          child: Container(
            decoration: BoxDecoration(
              color: dkBg(Colors.red),

              shape: BoxShape.circle,

              border: Border.all(color: dkLine(Colors.white), width: 3),

              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),

                  blurRadius: 6,

                  offset: const Offset(0, 2),
                ),
              ],
            ),

            child: Icon(
              AppIcons.location_on_rounded,

              size: 20,

              color: dkFg(Colors.white),
            ),
          ),
        ),
      );
    }

    // Live user/driver position marker.

    final position = _currentPosition;

    if (position != null) {
      markers.add(
        Marker(
          point: LatLng(position.latitude, position.longitude),

          width: 44,

          height: 44,

          child: Container(
            decoration: BoxDecoration(
              color: dkBg(Colors.white),

              shape: BoxShape.circle,

              border: Border.all(color: dkLine(Color(0xFF1E56EC)), width: 3),

              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),

                  blurRadius: 6,

                  offset: const Offset(0, 2),
                ),
              ],
            ),

            child: Icon(
              AppIcons.navigation_rounded,

              size: 20,

              color: dkFg(Color(0xFF1E56EC)),
            ),
          ),
        ),
      );
    }

    return markers;
  }

  /// Small floating card over the map: the tab title and the selected route

  /// (or a hint when nothing is selected yet).

  Widget _buildMapHeaderCard() {
    final hasRoute = _fromCity != null && _toCity != null;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),

      decoration: BoxDecoration(
        color: dkBg(Colors.white),

        borderRadius: BorderRadius.circular(16),

        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),

            blurRadius: 12,

            offset: const Offset(0, 4),
          ),
        ],
      ),

      child: Row(
        children: [
          Container(
            width: 42,

            height: 42,

            decoration: BoxDecoration(
              color: dkBg(const Color(0xFF0066FF).withValues(alpha: 0.08)),

              borderRadius: BorderRadius.circular(12),
            ),

            child: Icon(
              AppIcons.route_rounded,

              size: 22,

              color: dkFg(Color(0xFF0066FF)),
            ),
          ),

          const SizedBox(width: 12),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,

              children: [
                Text(
                  tr('Масир'),

                  style: TextStyle(
                    fontSize: 16,

                    fontWeight: FontWeight.w700,

                    color: dkFg(Colors.black87),
                  ),
                ),

                const SizedBox(height: 2),

                Text(
                  hasRoute
                      ? '${tr(_fromCity!)} → ${tr(_toCity!)}'
                      : tr('Масирро дар саҳифаи «Асосӣ» интихоб кунед'),

                  style: TextStyle(
                    fontSize: 12,

                    color: dkFgN(hasRoute
                        ? const Color(0xFF0066FF)
                        : Colors.grey[600]),

                    fontWeight: hasRoute ? FontWeight.w600 : FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),

          // Route loading indicator while OSRM geometry is being fetched.
          if (_isLoadingRouteGeometry)
            Padding(
              padding: EdgeInsets.only(left: 8),

              child: SizedBox(
                width: 16,

                height: 16,

                child: CircularProgressIndicator(
                  strokeWidth: 2,

                  color: dkFg(Color(0xFF1E56EC)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Formats OSRM meters as a short distance label (e.g. "185 км").

  String _formatDistance(double meters) => formatRouteDistance(meters);

  String _formatDuration(double seconds) => formatRouteDuration(seconds);

  String _formatArrival(double seconds) {
    if (seconds <= 0) return '-';
    final now = DateTime.now();
    final arrival = calculateArrival(now, seconds);
    final nextDay = arrival.day != now.day || arrival.month != now.month;
    final prefix = _isApproximateRoute ? tr('Тақрибан ') : '';
    return '$prefix${formatLocalTime(arrival)}${nextDay ? ' (+1 day)' : ''}';
  }


  Widget _buildRouteStatsCard() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Builder(
        builder: (context) {
          if ((_fromCity != null || _toCity != null) && !_hasRoutePoints) {
            return Padding(
              padding: EdgeInsets.all(12),
              child: Text(tr('Координатаи ин макон ҳанӯз илова нашудааст')),
            );
          }
          final hasOsrmTotals = _activeDistance > 0 && _activeDuration > 0;
          final remaining = _routeProgress ?? _computeRemaining();
          String distanceLabel;
          String distanceValue;
          String durationLabel;
          String durationValue;
          String arrivalValue;
          if (remaining != null &&
              remaining.remainingMeters > 0 &&
              remaining.remainingSeconds > 0) {
            distanceLabel = tr('Масофаи монда');
            distanceValue =
                tr('{v}{v2} монд', {'v': _isApproximateRoute ? '≈' : '', 'v2': _formatDistance(remaining.remainingMeters)});
            durationLabel = tr('Вақти монда');
            durationValue =
                tr('{v}{v2} монд', {'v': _isApproximateRoute ? '≈' : '', 'v2': _formatDuration(remaining.remainingSeconds)});
            arrivalValue = _formatArrival(remaining.remainingSeconds);
          } else {
            distanceLabel = tr('Масофа');
            distanceValue = hasOsrmTotals
                ? '${_isApproximateRoute ? 'в‰€' : ''}${_formatDistance(_activeDistance)}'
                : '—';
            durationLabel = tr('Вақти сафар');
            durationValue = hasOsrmTotals
                ? '${_isApproximateRoute ? 'в‰€' : ''}${_formatDuration(_activeDuration)}'
                : '—';
            arrivalValue = hasOsrmTotals
                ? _formatArrival(_activeDuration)
                : '—';
          }
          return Row(
            children: [
              _buildStatChip(
                icon: AppIcons.route_rounded,
                label: distanceLabel,
                value: distanceValue,
              ),
              _buildStatDivider(),
              _buildStatChip(
                icon: AppIcons.schedule_rounded,
                label: durationLabel,
                value: durationValue,
              ),
              _buildStatDivider(),
              _buildStatChip(
                icon: AppIcons.flag_rounded,
                label: tr('Вақти расидан'),
                value: arrivalValue,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Vertical separator between the stat chips.

  Widget _buildStatDivider() {
    return Container(width: 1, height: 40, color: dkBgN(Colors.grey[200]));
  }

  /// A single stat chip: circular blue icon badge + label + bold value.

  Widget _buildStatChip({
    required IconData icon,

    required String label,

    required String value,
  }) {
    return Expanded(
      child: Column(
        children: [
          Container(
            width: 34,

            height: 34,

            decoration: BoxDecoration(
              color: dkBg(const Color(0xFF1E56EC).withValues(alpha: 0.08)),

              shape: BoxShape.circle,
            ),

            child: Icon(icon, size: 18, color: dkFg(Color(0xFF1E56EC))),
          ),

          const SizedBox(height: 18),

          Text(
            label,

            style: TextStyle(fontSize: 10, color: dkFgN(Colors.grey[600])),

            maxLines: 1,

            overflow: TextOverflow.ellipsis,
          ),

          const SizedBox(height: 2),

          Text(
            value,

            style: TextStyle(
              fontSize: 12,

              fontWeight: FontWeight.bold,

              color: dkFg(Color(0xFF1E56EC)),
            ),

            maxLines: 1,

            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildLocationRow({
    required IconData icon,

    required String label,

    required Color color,

    String? selectedValue,

    VoidCallback? onTap,
  }) {
    final hasValue = selectedValue != null && selectedValue.isNotEmpty;

    // Styled for the blue gradient card: white text / translucent hints.

    return InkWell(
      onTap: onTap,

      borderRadius: BorderRadius.circular(8),

      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),

        child: Row(
          children: [
            Icon(icon, size: 20, color: dkFg(color)),

            const SizedBox(width: 12),

            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 320),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                layoutBuilder: (currentChild, previousChildren) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    ...previousChildren,
                    if (currentChild != null) currentChild,
                  ],
                ),
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0.12, 0),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: SizedBox(
                  key: ValueKey(hasValue ? selectedValue : label),
                  width: double.infinity,
                  child: Text(
                    hasValue ? tr(selectedValue) : label,
                    textAlign: TextAlign.left,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: hasValue ? FontWeight.w700 : FontWeight.w500,
                      color: dkFg(hasValue ? Colors.white : Colors.white70),
                    ),
                  ),
                ),
              ),
            ),

            if (hasValue)
              Icon(
                AppIcons.check_circle_rounded,

                size: 16,

                color: dkFg(Colors.white),
              ),

            Icon(
              AppIcons.arrow_forward_ios_rounded,

              size: 14,

              color: dkFg(Colors.white54),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== ROUTE SEARCH LOGIC ====================

  /// Opens the city selection modal bottom sheet and stores the result.

  Future<void> _showCityPicker({required bool isFrom}) async {
    final recentRoutes = await RecentRoutes.load();
    if (!mounted) return;
    RecentRoute? route;
    final selectedCity = await showCitySelectionSheet(
      context: context,

      title: isFrom ? tr('Аз куҷо меравед?') : tr('Ба куҷо рафтан мехоҳед?'),

      selectedCity: isFrom ? _fromCity : _toCity,

      recentRoutes: recentRoutes,

      onRoutePicked: (picked) => route = picked,
    );

    if ((selectedCity == null && route == null) || !mounted) return;

    _searchRequestId++;

    setState(() {
      if (route != null) {
        _fromCity = route!.from;
        _toCity = route!.to;
      } else if (isFrom) {
        _fromCity = selectedCity;

        // Keep From/To different — reset the other one if it now duplicates.

        if (_toCity == selectedCity) _toCity = null;
      } else {
        _toCity = selectedCity;

        if (_fromCity == selectedCity) _fromCity = null;
      }

      // Reset previous results when the route changes.

      _hasSearched = false;

      _isSearching = false;

      _searchError = false;

      _searchResults = [];
    });

    // Route changes should bind immediately to the map and the OSRM totals.
    _loadDrivingRoute();

    _focusMapOnRoute();
  }

  /// Runs the route search against the backend AND the orders saved on this
  /// device.

  ///

  /// 1. The server (`GET /api/trips?from=...&to=...`) returns ONLY the trips
  ///    drivers created for that exact route, so the main passenger screen
  ///    never displays announcements for another route.

  /// 2. Locally persisted announcements are merged in as a fallback (useful
  ///    while the backend is offline), keeping ONLY rides whose from AND to
  ///    locations PRECISELY match the searched route and still have free
  ///    seats.

  /// Results are sorted: exact matches first, then by departure time.

  bool _matchesRequestedRoute(DriverRide ride, String from, String to) {
    String normalize(String value) =>
        value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

    return normalize(ride.route.isNotEmpty ? ride.route.first : '') ==
            normalize(from) &&
        normalize(ride.route.length > 1 ? ride.route.last : '') ==
            normalize(to);
  }

  Future<void> _handleSearch() async {
    if (_fromCity == null || _toCity == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Лутфан ҷойи оғоз ва таъинро интихоб кунед')),

          behavior: SnackBarBehavior.floating,
        ),
      );

      return;
    }

    final requestId = ++_searchRequestId;
    final from = _fromCity!;
    final to = _toCity!;
    final searchStartedAt = DateTime.now();
    _rideDay = RideDay.all;

    unawaited(RecentRoutes.add(from, to));

    setState(() {
      _hasSearched = true;

      _isSearching = true;

      _searchError = false;

      _searchResults = [];
    });

    try {
      final rides = <DriverRide>[];

      final seenIds = <String>{};

      // 1) Backend trips, filtered server-side by the EXACT route.

      final serverTrips = await ApiService.fetchTrips(from: from, to: to);

      for (final trip in serverTrips) {
        final ride = DriverRide.fromMap(trip);

        if (_matchesRequestedRoute(ride, from, to) &&
            ride.availableSeats > 0 &&
            !hasDeparted(ride.departureTime) &&
            seenIds.add(ride.id)) {
          rides.add(ride);
        }
      }

      // 2) Local announcements as an offline fallback. Only trips whose
      //    from AND to PRECISELY match the search route are kept — an
      //    announcement for a different destination must never appear.

      final orders = await models.loadOrders();

      for (final order in orders) {
        final ride = orderToRide(order);

        if (ride == null) continue;

        if (ride.availableSeats > 0 &&
            !hasDeparted(ride.departureTime) &&
            ride.isExactMatch(from, to) &&
            seenIds.add(ride.id)) {
          rides.add(ride);
        }
      }

      rides.sort((a, b) {
        final aExact = a.isExactMatch(from, to) ? 0 : 1;

        final bExact = b.isExactMatch(from, to) ? 0 : 1;

        if (aExact != bExact) return aExact - bExact;

        return a.departureTime.compareTo(b.departureTime);
      });

      if (!mounted || requestId != _searchRequestId) return;

      setState(() => _searchResults = rides);
    } catch (_) {
      if (!mounted || requestId != _searchRequestId) return;

      setState(() => _searchError = true);
    } finally {
      if (mounted && requestId == _searchRequestId) {
        final elapsed = DateTime.now().difference(searchStartedAt);
        final remaining = _minimumSearchSkeletonDuration - elapsed;
        if (remaining > Duration.zero) await Future<void>.delayed(remaining);
        if (mounted && requestId == _searchRequestId) {
          setState(() => _isSearching = false);
        }
      }
    }
  }

  /// Silent background refresh: while the passenger has already searched,
  /// this re-fetches the server trips (plus the local offline fallback) and
  /// swaps the results WITHOUT flashing the loading spinner — so trips a
  /// driver just deleted disappear automatically from the open list.
  Future<void> _silentRefreshResults() async {
    final from = _fromCity;
    final to = _toCity;
    if (!_hasSearched || from == null || to == null || _isSearching) return;
    final requestId = _searchRequestId;
    try {
      final rides = <DriverRide>[];
      final seenIds = <String>{};

      // 1) Backend trips, filtered server-side by the EXACT route.
      final serverTrips = await ApiService.fetchTrips(from: from, to: to);
      for (final trip in serverTrips) {
        final ride = DriverRide.fromMap(trip);
        if (_matchesRequestedRoute(ride, from, to) &&
            ride.availableSeats > 0 &&
            !hasDeparted(ride.departureTime) &&
            seenIds.add(ride.id)) {
          rides.add(ride);
        }
      }

      // 2) Local announcements as an offline fallback (strict route match).
      final orders = await models.loadOrders();
      for (final order in orders) {
        final ride = orderToRide(order);
        if (ride == null) continue;
        if (ride.availableSeats > 0 &&
            !hasDeparted(ride.departureTime) &&
            ride.isExactMatch(from, to) &&
            seenIds.add(ride.id)) {
          rides.add(ride);
        }
      }

      rides.sort((a, b) {
        final aExact = a.isExactMatch(from, to) ? 0 : 1;
        final bExact = b.isExactMatch(from, to) ? 0 : 1;
        if (aExact != bExact) return aExact - bExact;
        return a.departureTime.compareTo(b.departureTime);
      });

      if (!mounted || requestId != _searchRequestId) return;
      setState(() => _searchResults = rides);
    } catch (_) {
      // Ignore transient network errors — keep the previous results.
    }
  }

  /// Results header + scrollable driver list, rendered below the panel.

  Widget _buildSearchResultsSection() {
    if (!_hasSearched) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,

      children: [
        const SizedBox(height: 28),

        Row(
          children: [
            Text(
              tr('Натиҷа:'),

              style: TextStyle(
                fontSize: 18,

                fontWeight: FontWeight.bold,

                color: dkFg(Colors.black87),
              ),
            ),

            const Spacer(),

            AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: child,
              ),
              child: _isSearching ? const SizedBox.shrink() : Text(
                      _searchResults.isEmpty
                          ? tr('Ягон мошин нест')
                          : tr('{length} мошин', {'length': _searchResults.length}),
                      key: const ValueKey('search-results-count'),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: dkFgN(_searchResults.isEmpty
                            ? Colors.grey[600]
                            : const Color(0xFF1E56EC)),
                      ),
                    ),
            ),
          ],
        ),

        const SizedBox(height: 18),

        if (!_isSearching && !_searchError && _searchResults.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Wrap(
              spacing: 8,
              children: [
                for (final day in RideDay.values)
                  ChoiceChip(
                    label: Text(tr(day.label)),
                    selected: _rideDay == day,
                    onSelected: (_) => setState(() => _rideDay = day),
                  ),
              ],
            ),
          ),

        if (!_isSearching &&
            !_searchError &&
            (_womenFamiliesOnly ||
                _searchResults.any((ride) => ride.womenFamilies)))
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FilterChip(
              label: Text(tr('Барои занон ва оилаҳо')),
              selected: _womenFamiliesOnly,
              onSelected: (value) =>
                  setState(() => _womenFamiliesOnly = value),
            ),
          ),

        if (_isSearching)
          DriverRideCardSkeletonList(
            itemCount: 2,
            animate: _currentIndex == 0,
          )
        else if (_searchError)
          Container(
            width: double.infinity,

            padding: const EdgeInsets.all(24),

            decoration: BoxDecoration(
              color: dkBg(Colors.white),

              borderRadius: BorderRadius.circular(16),

              border: Border.all(color: dkEdge(Colors.grey[200]!), width: 1),
            ),

            child: Column(
              children: [
                Icon(
                  AppIcons.cloud_off_rounded,

                  size: 48,

                  color: dkFgN(Colors.grey[400]),
                ),

                const SizedBox(height: 12),

                Text(
                  tr('Хатогӣ дар ҷустуҷӯ'),

                  style: TextStyle(
                    fontSize: 16,

                    fontWeight: FontWeight.w600,

                    color: dkFg(Colors.black87),
                  ),
                ),

                const SizedBox(height: 4),

                Text(
                  tr('Боркунии маълумот хомӯш шуд. Бори дигар кӯшиш кунед.'),

                  textAlign: TextAlign.center,

                  style: TextStyle(fontSize: 13, color: dkFgN(Colors.grey[600])),
                ),

                const SizedBox(height: 12),

                ElevatedButton.icon(
                  onPressed: _handleSearch,

                  icon: const Icon(AppIcons.refresh_rounded, size: 18),

                  label: Text(tr('Аз нав кӯшиш')),

                  style: ElevatedButton.styleFrom(
                    backgroundColor: dkBg(Color(0xFF0066FF)),

                    foregroundColor: dkOn(Colors.white),

                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                ),
              ],
            ),
          )
        else if (_shownResults.isEmpty &&
            _searchResults.isNotEmpty &&
            _rideDay != RideDay.all)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Center(
              child: Text(
                tr('Дар ин рӯз сафар нест'),
                style: TextStyle(
                  fontSize: 14,
                  color: dkFgN(Colors.grey[600]),
                ),
              ),
            ),
          )
        else if (_shownResults.isEmpty)
          _buildEmptyStateCard()
        else
          ListView.separated(
            shrinkWrap: true,

            // Without this the list adds the status bar height above itself.
            padding: EdgeInsets.zero,

            physics: const NeverScrollableScrollPhysics(),

            itemCount: _shownResults.length,

            separatorBuilder: (_, _) => const SizedBox(height: 12),

            itemBuilder: (context, index) {
              final ride = _shownResults[index];

              return AnnouncementEntryAnimation(
                key: ValueKey('search-${ride.id}'),
                index: index,
                child: DriverRideCard(
                  ride: ride,
                  searchFrom: _fromCity!,
                  searchTo: _toCity!,
                  onTap: () {
                    AppRoute.push<void>(
                      context,
                      TripDetailScreen(
                        trip: ride.toMap(),
                        passengerName: widget.passengerName,
                        passengerPhone: widget.passengerPhone,
                      ),
                    );
                  },
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildEmptyStateCard() {
    final imageWidth = math
        .min(280.0, MediaQuery.sizeOf(context).width - 80)
        .clamp(120.0, 280.0)
        .toDouble();
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
      decoration: BoxDecoration(
        color: dkPopup(Color(0xFFF8FAFC)),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: dkEdge(Colors.grey[200]!)),
      ),
      child: Column(
        children: [
          ChromaKeyImage(
            assetPath: dkAsset('assets/not result.png'),
            width: imageWidth,
            height: imageWidth * 2 / 3,
          ),
          const SizedBox(height: 8),
          Text(
            tr('Ҳоло дар ин масир ронанда нест!'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: dkFg(Color(0xFF26364A)),
            ),
          ),
          const SizedBox(height: 14),
          _buildRouteAlertButton(_fromCity!, _toCity!),
        ],
      ),
    );
  }

  Widget _buildRouteAlertButton(String from, String to) => RouteAlertButton(
    // A new route starts with a fresh button.
    key: ValueKey('route-alert-$from-$to'),
    onSubscribe: () => ApiService.createRouteAlert(from: from, to: to),
  );

  // ==================== MESSAGES TAB ====================

  Widget _buildMessagesTab() {
    if (_bookingMessages.isNotEmpty) {
      return Column(
        children: [
          _buildPassengerMessageHeader(),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              itemCount: _bookingMessages.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final message = _bookingMessages[index];
                final status = message['status']?.toString() ?? 'pending';
                final approved = status == 'approved';
                final cancelled = status == 'cancelled';
                final expired = isExpiredBooking(message);
                final rejected = status == 'rejected' || cancelled;
                final color = approved
                    ? const Color(0xFF159957)
                    : rejected
                    ? const Color(0xFFD64545)
                    : const Color(0xFF1769E0);
                final parcel = isParcel(message);
                final title = cancelled
                    ? tr('Шумо бронро бекор кардед')
                    : expired
                    ? tr('Ронанда ҷавоб надод')
                    : approved
                    ? parcel
                          ? tr('Посылка қабул шуд')
                          : tr('Брон тасдиқ шуд')
                    : rejected
                    ? parcel
                          ? tr('Посылка қабул нашуд')
                          : tr('Брон рад шуд')
                    : parcel
                    ? tr('Дархости посылка')
                    : tr('Дархости брон');
                final detail = (message['driver_message']?.toString().trim().isNotEmpty == true)
                    ? message['driver_message'].toString()
                    : tr(message['decision_message']?.toString() ?? '');
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: dkBg(Colors.white),
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: dkEdge(color.withValues(alpha: 0.16))),
                    boxShadow: [
                      BoxShadow(
                        color: dkShadow(color.withValues(alpha: 0.08)),
                        blurRadius: 16,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _bookingMessageAvatar(
                        message['driver_avatar_url']?.toString() ?? '',
                        approved
                            ? AppIcons.check_rounded
                            : rejected
                            ? AppIcons.close_rounded
                            : AppIcons.hourglass_top_rounded,
                        color,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                                color: dkFg(color),
                              ),
                            ),
                            const SizedBox(height: 3),
                            DriverRatingBadge.fromMap(
                              message,
                              color: dkFg(Colors.grey[600]!),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              cancelled
                                  ? cancelReasonName(message['cancel_reason'])
                                  : detail.isNotEmpty
                                  ? detail
                                  : tr('Ҷавоби ронанда ҳоло интизор аст.'),
                              style: TextStyle(
                                fontSize: 13.5,
                                height: 1.35,
                                color: dkFg(Colors.black87),
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '${tr('${message['from_location'] ?? ''}')} → ${tr('${message['to_location'] ?? ''}')}',
                              style: TextStyle(
                                fontSize: 12,
                                color: dkFgN(Colors.grey[600]),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (_offlineBookings)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  _savedRideDetails(message),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFg(Colors.black87),
                                  ),
                                ),
                              ),
                            if (parcel)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: ParcelInfo(booking: message),
                              ),
                            if (seatNames(message['seats']).isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  seatNames(message['seats']),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFg(Colors.black87),
                                  ),
                                ),
                              ),
                            if (message['no_show'] == true)
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  tr('Ронанда қайд кард, ки шумо наомадед'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: dkFg(const Color(0xFFD97706)),
                                  ),
                                ),
                              ),
                            if (status == 'pending')
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Text(
                                  tr('Агар ронанда дар 15 дақиқа ҷавоб надиҳад, дархост пӯшида мешавад.'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: dkFgN(Colors.grey[600]),
                                  ),
                                ),
                              ),
                            if (!rejected)
                              Wrap(
                                spacing: 8,
                                crossAxisAlignment: WrapCrossAlignment.end,
                                children: [
                                  _buildCallDriver(message),
                                  if (approved)
                                    ReportUserButton(
                                      bookingId: '${message['id']}',
                                    ),
                                  if (approved &&
                                      !parcel &&
                                      message['trip_status'] == 'completed' &&
                                      message['no_show'] != true)
                                    LostItemPassenger(
                                      key: ValueKey(
                                        'lost-${message['id']}-${message['lost_item_status']}',
                                      ),
                                      booking: message,
                                    ),
                                  if (approved &&
                                      !parcel &&
                                      message['trip_status'] != 'completed')
                                    const Padding(
                                      padding: EdgeInsets.only(top: 6),
                                      child: SosButton(),
                                    ),
                                  if (approved &&
                                      !parcel &&
                                      message['trip_status'] != 'completed' &&
                                      message['no_show'] != true)
                                    Padding(
                                      padding: const EdgeInsets.only(top: 6),
                                      child: ShareTripButton(booking: message),
                                    ),
                                  if (message['trip_status'] != 'completed' &&
                                      message['no_show'] != true)
                                    CancelBookingButton(
                                      onCancel: (reason) =>
                                          _cancelBooking(message, reason),
                                    ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      );
    }
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,

        children: [
          Icon(LucideIcons.messageCircle, size: 64, color: dkFgN(Colors.grey[400])),

          const SizedBox(height: 16),

          Text(
            tr('Сообщения'),

            style: TextStyle(
              fontSize: 18,

              fontWeight: FontWeight.w600,

              color: dkFgN(Colors.grey[600]),
            ),
          ),

          const SizedBox(height: 8),

          Text(
            tr('Дар ин ҷо паёмҳо пайдо мешаванд'),

            style: TextStyle(fontSize: 13, color: dkFgN(Colors.grey[400])),
          ),
        ],
      ),
    );
  }

  /// The driver's number, which the server sends to a passenger who booked.
  Future<void> _cancelBooking(
    Map<String, dynamic> booking,
    String reason,
  ) async {
    final result = await ApiService.cancelBooking(
      bookingId: '${booking['id']}',
      reason: reason,
    );
    if (!mounted) return;
    if (result['ok'] == true) {
      await _loadPassengerBookingMessages();
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('${result['error'] ?? tr('Хатогӣ рӯй дод')}')),
    );
  }

  Widget _buildCallDriver(Map<String, dynamic> booking) {
    final phone = booking['driver_phone']?.toString() ?? '';
    if (phone.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: TextButton.icon(
        onPressed: () async {
          final opened = await PhoneDialer.open(phone);
          if (opened || !mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr('Барномаи занг кушода нашуд'))),
          );
        },
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14),
          backgroundColor: dkBg(const Color(0xFF159957).withValues(alpha: 0.10)),
          foregroundColor: dkFg(const Color(0xFF159957)),
          shape: const StadiumBorder(),
        ),
        icon: const Icon(AppIcons.phone_rounded, size: 18),
        label: Text(phone),
      ),
    );
  }

  /// The status icon, or the driver's picture with a small status badge.
  Widget _bookingMessageAvatar(String url, IconData icon, Color color) {
    final statusCircle = Container(
      width: 46,
      height: 46,
      decoration: BoxDecoration(
        color: dkBg(color.withValues(alpha: 0.1)),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, color: dkFg(color)),
    );
    if (url.isEmpty) return statusCircle;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        UserAvatar(url: url, size: 46, fallback: statusCircle),
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(
              color: dkBg(Colors.white),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 14, color: dkFg(color)),
          ),
        ),
      ],
    );
  }

  /// The departure time and the car, from the lines a family would get.
  String _savedRideDetails(Map<String, dynamic> booking) => tripMessage({
    for (final key in const [
      'departure_time',
      'car_brand',
      'car_model',
      'car_color',
      'car_plate',
    ])
      key: booking[key],
  }).split('\n').skip(2).join('\n');

  Widget _buildPassengerMessageHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 12, 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  dkCard(AppColors.primaryBlue.withValues(alpha: 0.06)),
                  dkCard(AppColors.primaryBlue.withValues(alpha: 0.14)),
                ],
              ),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: dkEdge(AppColors.primaryBlue.withValues(alpha: 0.18)),
                width: 1,
              ),
            ),
            child: Text(
              tr('Паёмҳо'),
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: dkFg(AppColors.textPrimary),
              ),
            ),
          ),
          const Spacer(),
          if (_offlineBookings) ...[
            Icon(
              AppIcons.cloud_off_rounded,
              size: 16,
              color: dkFgN(Colors.grey[600]),
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                tr('Бе интернет'),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: dkFgN(Colors.grey[600]),
                ),
              ),
            ),
          ],
          IconButton(
            onPressed: _clearPassengerMessages,
            tooltip: tr('Ҳамаашро тоза кардан'),
            icon: Icon(
              AppIcons.delete_sweep_rounded,
              color: dkFg(Color(0xFFD64545)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _clearPassengerMessages() async {
    _bookingMessagesLoadGeneration++;
    final clearedIds = _bookingMessages
        .map((message) => message['id']?.toString())
        .whereType<String>()
        .toSet();
    _clearedBookingMessageIds.addAll(clearedIds);
    setState(() {
      _bookingMessages.clear();
      _unreadBookingMessages = 0;
    });
    unawaited(BookingCache.save(widget.passengerPhone, const []));
    final cleared = await ApiService.deleteAllBookings(
      passengerPhone: widget.passengerPhone,
    );
    if (!mounted || !cleared) return;
    // The server hides them now, and shows one again when the driver answers.
    _bookingMessagesLoadGeneration++;
    _clearedBookingMessageIds.removeAll(clearedIds);
  }

  // ==================== PROFILE TAB ====================

  Widget _buildProfileTab() {
    return ProfileScreen(
      initialName: widget.passengerName,

      initialPhone: widget.passengerPhone,
    );
  }

  /// The "Все объявления" tab: shows every driver announcement (all orders)
  /// in one place — nothing is filtered by a route here. Using a fresh
  /// [ValueKey] on the epoch counter forces a rebuild + reload every time the
  /// tab is opened.
  Widget _buildAdsTab() {
    return AllAdsScreen(
      key: ValueKey('ads_tab_$_adsTabEpoch'),
      passengerName: widget.passengerName,
      passengerPhone: widget.passengerPhone,
    );
  }

  // ==================== BOTTOM NAVIGATION ====================

  Widget _buildBottomNavigation() {
    return AppBottomNav(
      currentIndex: _currentIndex,
      onTap: (index) {
        setState(() {
          _currentIndex = index;
          // Opening the messages again may find the internet back.
          if (_offlineBookings) unawaited(_loadPassengerBookingMessages());
          _mountedTabs.add(index);
          if (index == 1) _adsTabEpoch++;
        });
        if (index == 2) {
          _loadDrivingRoute();
          _focusMapOnRoute();
          Future.microtask(() => _startLocationTracking());
        } else {
          _positionSubscription?.cancel();
          _positionSubscription = null;
          _isTracking = false;
        }
      },
      items: [
        AppNavItem(icon: LucideIcons.home, label: trNav('Асосӣ')),
        AppNavItem(icon: LucideIcons.clipboardList, label: trNav('Эълонҳо')),
        AppNavItem(icon: LucideIcons.road, label: trNav('Масир')),
        AppNavItem(icon: LucideIcons.messageCircle, label: trNav('Паёмҳо')),
        AppNavItem(icon: LucideIcons.userRound, label: trNav('Профил')),
      ],
    );
  }
}

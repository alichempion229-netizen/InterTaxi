import '../widgets/user_avatar.dart';
import '../widgets/driver_rating_badge.dart';
import '../widgets/women_families.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'dart:async';

import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/app_icons.dart';
import 'package:flutter/material.dart';

import '../models/intertaxi_models.dart' as models;
import '../models/car_color.dart';
import '../services/api_service.dart';
import '../services/socket_service.dart';
import '../widgets/announcement_entry_animation.dart';
import '../screens/trip_detail_screen.dart';
import '../utils/app_route.dart';
import '../utils/route_metrics.dart';

/// InterTaxi — "Все объявления" tab.
///
/// Shows EVERY order / announcement left by drivers: the ones stored on this
/// device (SharedPreferences `saved_orders`) merged with the trips that have
/// reached the Flask backend (REST `GET /api/trips`). Unlike the home tab,
/// nothing here is filtered by a route — every driver ad is visible.
class AllAdsScreen extends StatefulWidget {
  final String passengerName;
  final String passengerPhone;

  const AllAdsScreen({
    super.key,
    this.passengerName = '',
    this.passengerPhone = '',
  });

  @override
  State<AllAdsScreen> createState() => _AllAdsScreenState();
}

/// One announcement shown in the list (local device order OR backend trip).
class _AdItem {
  final String id;
  final String fromLocation;
  final String toLocation;
  final String price;
  final int seats;
  final int durationMinutes;
  final DateTime? departureTime;
  final DateTime? createdAt;
  final String driverName;
  final String driverAvatarUrl;
  final double driverRating;
  final int driverRatingCount;
  final bool womenFamilies;
  final int parcelPrice;
  final String driverPhone;
  final String carBrand;
  final String carModel;
  final String carColor;
  final String carPlate;
  final String notes;
  final String source; // 'local' | 'backend'

  const _AdItem({
    required this.id,
    required this.fromLocation,
    required this.toLocation,
    required this.price,
    required this.seats,
    required this.durationMinutes,
    required this.departureTime,
    required this.createdAt,
    required this.driverName,
    this.driverAvatarUrl = '',
    this.driverRating = 0,
    this.driverRatingCount = 0,
    this.womenFamilies = false,
    this.parcelPrice = 0,
    required this.driverPhone,
    required this.carBrand,
    required this.carModel,
    required this.carColor,
    required this.carPlate,
    required this.notes,
    required this.source,
  });

  /// [avatarUrl] comes from the server copy of the same announcement.
  factory _AdItem.fromOrder(
    models.Order o, {
    String avatarUrl = '',
    double rating = 0,
    int ratingCount = 0,
    bool womenFamilies = false,
    int parcelPrice = 0,
  }) {
    return _AdItem(
      id: o.id,
      fromLocation: o.fromLocation,
      toLocation: o.toLocation,
      price: o.price,
      seats: o.seats,
      durationMinutes: o.durationMinutes,
      departureTime: DateTime.tryParse(o.departureTime),
      createdAt: DateTime.tryParse(o.createdAt),
      driverName: o.driverName,
      driverAvatarUrl: avatarUrl,
      driverRating: rating,
      driverRatingCount: ratingCount,
      womenFamilies: womenFamilies,
      parcelPrice: parcelPrice,
      driverPhone: o.driverPhone,
      carBrand: o.carBrand,
      carModel: o.carModel,
      carColor: o.carColor,
      carPlate: o.carPlate,
      notes: o.notes,
      source: 'local',
    );
  }

  bool get hasLeft => departureTime != null && hasDeparted(departureTime!);

  factory _AdItem.fromTrip(Map<String, dynamic> t) {
    final carBrand = '${t['car_brand'] ?? ''}'.trim();
    final carModel = '${t['car_model'] ?? ''}'.trim();
    final durationMinutes =
        int.tryParse(
          '${t['duration_minutes'] ?? t['durationMinutes'] ?? ''}',
        ) ??
        0;
    return _AdItem(
      id: '${t['id'] ?? ''}',
      fromLocation: '${t['from_location'] ?? ''}',
      toLocation: '${t['to_location'] ?? ''}',
      price: '${t['price'] ?? ''}',
      seats: (t['available_seats'] as num?)?.toInt() ?? 0,
      durationMinutes: durationMinutes,
      departureTime: DateTime.tryParse('${t['departure_time'] ?? ''}'),
      createdAt: DateTime.tryParse('${t['created_at'] ?? ''}'),
      driverName: '${t['driver_name'] ?? ''}',
      driverAvatarUrl: '${t['driver_avatar_url'] ?? ''}',
      driverRating: double.tryParse('${t['driver_rating']}') ?? 0,
      driverRatingCount: int.tryParse('${t['driver_rating_count']}') ?? 0,
      womenFamilies: t['women_families'] == true,
      parcelPrice: int.tryParse('${t['parcel_price']}') ?? 0,
      driverPhone: '${t['driver_phone'] ?? ''}',
      carBrand: carBrand,
      carModel: carModel,
      carColor: '${t['car_color'] ?? ''}',
      carPlate: '${t['car_plate'] ?? ''}',
      notes: '',
      source: 'backend',
    );
  }
}

class _AllAdsScreenState extends State<AllAdsScreen> {
  bool _isLoading = true;
  String? _error;
  List<_AdItem> _ads = [];
  StreamSubscription<Map<String, dynamic>>? _newTripSubscription;

  double _listBottomPadding(BuildContext context) =>
      76 + 14 + MediaQuery.of(context).padding.bottom + 24;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadAds();
      });
    });
    _newTripSubscription = SocketService.instance.onNewTrip.listen((trip) {
      if (!mounted) return;
      final item = _AdItem.fromTrip(trip);
      if (item.fromLocation.isEmpty || item.toLocation.isEmpty) return;
      setState(() {
        _ads.removeWhere((ad) => ad.id == item.id);
        _ads.insert(0, item);
      });
    });
  }

  @override
  void dispose() {
    _newTripSubscription?.cancel();
    super.dispose();
  }

  Future<void> _loadAds() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      // 1) All orders saved on this device (driver announcements).
      final localOrders = await models.loadOrders();

      // 2) Trips that have reached the Flask backend (best-effort).
      final backendTrips = await ApiService.fetchTrips();

      if (!mounted) return;

      final items = <String, _AdItem>{};

      // Backend first, then local — a local item with the same id wins.
      for (final t in backendTrips) {
        final item = _AdItem.fromTrip(t);
        if (item.fromLocation.isEmpty || item.toLocation.isEmpty) continue;
        if (item.hasLeft) continue;
        items[item.id.isEmpty ? 'backend:${items.length}' : item.id] = item;
      }
      for (final o in localOrders) {
        final item = _AdItem.fromOrder(
          o,
          avatarUrl: items[o.id]?.driverAvatarUrl ?? '',
          rating: items[o.id]?.driverRating ?? 0,
          ratingCount: items[o.id]?.driverRatingCount ?? 0,
          womenFamilies: items[o.id]?.womenFamilies ?? false,
          parcelPrice: items[o.id]?.parcelPrice ?? 0,
        );
        if (item.fromLocation.isEmpty || item.toLocation.isEmpty) continue;
        if (item.hasLeft) continue;
        items[item.id.isEmpty ? 'local:${items.length}' : item.id] = item;
      }

      final list = items.values.toList()
        ..sort((a, b) {
          // Newest post first; fall back to nearest departure.
          final aTime = a.createdAt ?? a.departureTime;
          final bTime = b.createdAt ?? b.departureTime;
          if (aTime != null && bTime != null) {
            return bTime.compareTo(aTime);
          }
          if (aTime != null) return -1;
          if (bTime != null) return 1;
          return 0;
        });

      setState(() => _ads = list);
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error =
            tr('Хатогӣ ҳангоми боркунии эълонҳо: {e}', {'e': e}),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 40),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: Container(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                  decoration: BoxDecoration(
                    color: dkBg(Color(0xFFEAF2FF)),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: dkEdge(Color(0x260066FF))),
                  ),
                  child: Text(
                    tr('Ҳамаи эълонҳо'),
                    style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                      color: dkFg(Colors.black87),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Expanded(child: _buildBody()),
      ],
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return const _AllAdsSkeletonList();
    }

    if (_error != null) {
      return _MessageBlock(
        icon: AppIcons.error_outline_rounded,
        title: AppLocalizations.translate('Хатогӣ'),
        subtitle: _error!,
      );
    }

    if (_ads.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadAds,
        color: dkFg(const Color(0xFF0066FF)),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: _listBottomPadding(context)),
          children: [
            SizedBox(height: MediaQuery.sizeOf(context).height * 0.2),
            Image.asset(
              dkAsset('assets/not announce.png'),
              height: 180,
              fit: BoxFit.contain,
            ),
            const SizedBox(height: 12),
            Text(
              tr('Ҳоло эълон нест!'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: dkFg(Colors.black87),
              ),
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _loadAds,
      color: dkFg(const Color(0xFF0066FF)),
      child: ListView.separated(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(20, 0, 20, _listBottomPadding(context)),
        itemCount: _ads.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final item = _ads[index];
          return AnnouncementEntryAnimation(
            key: ValueKey('announcement-${item.id}'),
            index: index,
            child: _AdCard(
              item: item,
              onTap: () => AppRoute.push<void>(
                context,
                TripDetailScreen(
                  trip: {
                    'id': item.id,
                    'from_location': item.fromLocation,
                    'to_location': item.toLocation,
                    'price': item.price,
                    'available_seats': item.seats,
                    'status': 'active',
                    'duration_minutes': item.durationMinutes,
                    'departure_time': item.departureTime?.toIso8601String() ?? '',
                    'driver_name': item.driverName,
                    'driver_phone': item.driverPhone,
                    'driver_rating': item.driverRating,
                    'driver_rating_count': item.driverRatingCount,
                    'women_families': item.womenFamilies,
                    'parcel_price': item.parcelPrice,
                    'car_brand': item.carBrand,
                    'car_model': item.carModel,
                    'car_color': item.carColor,
                    'car_plate': item.carPlate,
                  },
                  passengerName: widget.passengerName,
                  passengerPhone: widget.passengerPhone,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _AllAdsSkeletonList extends StatefulWidget {
  const _AllAdsSkeletonList();

  @override
  State<_AllAdsSkeletonList> createState() => _AllAdsSkeletonListState();
}

class _AllAdsSkeletonListState extends State<_AllAdsSkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion == reduceMotion &&
        (_controller.isAnimating || reduceMotion)) {
      return;
    }
    _reduceMotion = reduceMotion;
    if (reduceMotion) {
      _controller.stop();
      _controller.value = 0;
    } else {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _placeholder(double width, double height, {double radius = 5}) {
    final block = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: dkBg(Color(0xFFE9EEF5)),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    // In the dark theme each block shimmers by itself, like the search
    // skeletons: a sweep over the whole card cannot be seen on navy.
    if (!ThemeSetting.dark.value || _reduceMotion) return block;
    return AnimatedBuilder(
      animation: _controller,
      child: block,
      builder: (context, child) {
        final shift = -1.2 + 2.4 * _controller.value;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (bounds) => LinearGradient(
            begin: Alignment(shift, 0),
            end: Alignment(shift + 1.2, 0),
            colors: const [
              DarkColors.raised,
              DarkColors.background,
              DarkColors.raised,
            ],
            stops: const [0.2, 0.5, 0.8],
          ).createShader(bounds),
          child: child,
        );
      },
    );
  }

  Widget _infoRow({double labelWidth = 54, double valueWidth = 118}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          children: [
            _placeholder(17, 17, radius: 9),
            const SizedBox(width: 10),
            _placeholder(labelWidth, 12),
            const SizedBox(width: 12),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _placeholder(valueWidth, 13),
              ),
            ),
          ],
        ),
      );

  Widget _card() => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: dkBg(Colors.white),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: dkEdge(Color(0x260066FF))),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0D000000),
          blurRadius: 10,
          offset: Offset(0, 4),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: dkBg(Color(0xFFF4F8FF)),
            borderRadius: BorderRadius.all(Radius.circular(12)),
          ),
          child: Row(
          children: [
            _placeholder(18, 18, radius: 9),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _placeholder(104, 16),
              ),
            ),
            const SizedBox(width: 8),
            _placeholder(18, 18, radius: 9),
            const SizedBox(width: 8),
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: _placeholder(92, 16),
              ),
            ),
          ],
          ),
        ),
        Divider(height: 24, color: dkLine(Color(0xFFEEF1F5))),
        _infoRow(labelWidth: 42, valueWidth: 88),
        _infoRow(labelWidth: 50, valueWidth: 64),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cards = ListView.separated(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        76 + 14 + MediaQuery.of(context).padding.bottom + 24,
      ),
      itemCount: 2,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, _) => _card(),
    );
    if (_reduceMotion || ThemeSetting.dark.value) return cards;
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => ShaderMask(
        blendMode: BlendMode.srcATop,
        shaderCallback: (bounds) => LinearGradient(
          begin: Alignment(-1.2 + 2.4 * _controller.value, 0),
          end: Alignment(-0.2 + 2.4 * _controller.value, 0),
          colors: [
            dkCard(Color(0xFFE9EEF5)),
            dkCard(Color(0xFFF8FAFD)),
            dkCard(Color(0xFFE9EEF5)),
          ],
          stops: const [0.35, 0.5, 0.65],
        ).createShader(bounds),
        child: cards,
      ),
    );
  }
}

class _MessageBlock extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _MessageBlock({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 64, color: dkFgN(Colors.grey[400])),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: dkFg(Colors.black54),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: dkFg(Colors.grey)),
            ),
          ],
        ),
      ),
    );
  }
}

class _AdCard extends StatelessWidget {
  final _AdItem item;
  final VoidCallback onTap;

  const _AdCard({required this.item, required this.onTap});

  String _formatDateTime(DateTime? dt) {
    if (dt == null) return '';
    final day = dt.day.toString().padLeft(2, '0');
    final month = dt.month.toString().padLeft(2, '0');
    final hour = dt.hour.toString().padLeft(2, '0');
    final minute = dt.minute.toString().padLeft(2, '0');
    return '$day.$month.${dt.year} $hour:$minute';
  }

  String _formatDuration(int totalMinutes) {
    if (totalMinutes <= 0) return '';
    final hours = totalMinutes ~/ 60;
    final minutes = totalMinutes % 60;
    if (hours == 0) return tr('{minutes} дақиқа', {'minutes': minutes});
    if (minutes == 0) return tr('{hours} соат', {'hours': hours});
    return tr('{hours} соат {minutes} дақиқа', {'hours': hours, 'minutes': minutes});
  }

  Color _carColor(String value) => carColorSwatch(value, fallback: Colors.grey);

  /// The driver's picture and name.
  Widget _driverRow() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          UserAvatar(
            url: item.driverAvatarUrl,
            size: 40,
            fallback: Icon(
              AppIcons.person_rounded,
              color: dkFg(const Color(0xFF0066FF)),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.driverName.isEmpty ? tr('Ронанда') : item.driverName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: dkFg(Colors.black87),
                  ),
                ),
                DriverRatingBadge(
                  rating: item.driverRating,
                  count: item.driverRatingCount,
                  color: dkFg(Colors.black54),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final carParts = <String>[
      item.carBrand,
      item.carModel,
    ].map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
    final carLabelParts = <String>[
      carParts.join(' '),
      item.carColor,
      item.carPlate,
    ].where((s) => s.isNotEmpty).toList();
    final carLabel = carLabelParts.join(' • ');

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
      borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: dkEdge(const Color(0xFF0066FF).withValues(alpha: 0.15)),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Route row
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: dkBg(Color(0xFFF4F8FF)),
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
            child: Row(
            children: [
              Icon(
                AppIcons.trip_origin_rounded,
                size: 18,
                color: dkFg(Color(0xFF0066FF)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(item.fromLocation),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: dkFg(Colors.black87),
                  ),
                ),
              ),
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  AppIcons.arrow_forward_rounded,
                  size: 18,
                  color: dkFg(Colors.grey),
                ),
              ),
              Icon(
                AppIcons.location_on_rounded,
                size: 18,
                color: dkFg(Colors.redAccent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr(item.toLocation),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: dkFg(Colors.black87),
                  ),
                ),
              ),
            ],
            ),
          ),
          Divider(height: 24, color: dkLine(Color(0xFFEEF1F5))),

          // Info rows
          _infoRow(
            AppIcons.payments_rounded,
            tr('Нарх'),
            tr('{price} сомонӣ', {'price': item.price.isEmpty ? '—' : item.price}),
          ),
          _infoRow(
            AppIcons.event_seat_rounded,
            tr('Ҷойҳо'),
            item.seats <= 0 ? '—' : tr('{seats} ҷой', {'seats': item.seats}),
          ),
          _driverRow(),
          if (item.womenFamilies) ...[
            const SizedBox(height: 8),
            const WomenFamiliesBadge(),
          ],
          if (false) ...[
          if (_formatDuration(item.durationMinutes).isNotEmpty)
            _infoRow(
              AppIcons.timelapse_rounded,
              tr('Давомнокӣ'),
              _formatDuration(item.durationMinutes),
            ),
          if (_formatDateTime(item.departureTime).isNotEmpty)
            _infoRow(
              AppIcons.schedule_rounded,
              tr('Рафтан'),
              _formatDateTime(item.departureTime),
            ),
          if (carLabel.isNotEmpty) _vehicleInfoRow(carLabel),
          if (item.driverName.isNotEmpty)
            _infoRow(
              AppIcons.person_rounded,
              tr('Ронанда'),
              item.driverName,
            ),
          if (item.driverPhone.isNotEmpty)
            _infoRow(
              AppIcons.phone_rounded,
              tr('Телефон'),
              item.driverPhone,
            ),
          if (item.notes.isNotEmpty)
            _infoRow(AppIcons.sticky_note_2_rounded, tr('Изоҳа'), item.notes),
          ],
          const SizedBox(height: 4),
        ],
      ),
      ),
    );
  }

  Widget _vehicleInfoRow(String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            AppIcons.directions_car_rounded,
            size: 17,
            color: dkFg(Color(0xFF0066FF)),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 78,
            child: Text(
              tr('Мошин'),
              style: TextStyle(
                fontSize: 13,
                color: dkFg(Colors.grey),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                if (item.carColor.trim().isNotEmpty)
                  Container(
                    width: 14,
                    height: 14,
                    decoration: BoxDecoration(
                      color: _carColor(item.carColor),
                      shape: BoxShape.circle,
                      border: Border.all(color: dkEdge(Colors.black26)),
                    ),
                  ),
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 13.5,
                    color: dkFg(Colors.black87),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: dkFg(Color(0xFF0066FF))),
          const SizedBox(width: 10),
          SizedBox(
            width: 78,
            child: Text(
              label,
              style: TextStyle(
                fontSize: 13,
                color: dkFg(Colors.grey),
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: TextStyle(
                fontSize: 13.5,
                color: dkFg(Colors.black87),
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SourceBadge extends StatelessWidget {
  final String source;

  const _SourceBadge({required this.source});

  @override
  Widget build(BuildContext context) {
    final isLocal = source == 'local';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: dkBg(isLocal
            ? const Color(0xFF0066FF).withValues(alpha: 0.1)
            : Colors.green.withValues(alpha: 0.1)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        isLocal ? tr('Локалӣ') : tr('Сервер'),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w700,
          color: dkFgN(isLocal ? const Color(0xFF0066FF) : Colors.green[700]),
        ),
      ),
    );
  }
}

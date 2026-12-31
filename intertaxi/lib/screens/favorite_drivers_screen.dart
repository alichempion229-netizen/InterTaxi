import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../models/driver_ride_model.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';
import '../utils/app_route.dart';
import '../widgets/driver_rating_badge.dart';
import '../widgets/snow_overlay.dart';
import '../widgets/user_avatar.dart';
import 'trip_detail_screen.dart';

/// The passenger's favourite drivers and the rides they offer now.
class FavoriteDriversScreen extends StatefulWidget {
  final String passengerName;
  final String passengerPhone;

  /// Null when the list could not be loaded.
  final Future<List<Map<String, dynamic>>?> Function() load;
  final Future<bool> Function(String id) remove;

  const FavoriteDriversScreen({
    super.key,
    this.passengerName = '',
    this.passengerPhone = '',
    this.load = ApiService.fetchFavoriteDrivers,
    this.remove = ApiService.removeFavoriteDriver,
  });

  @override
  State<FavoriteDriversScreen> createState() => _FavoriteDriversScreenState();
}

class _FavoriteDriversScreenState extends State<FavoriteDriversScreen> {
  List<Map<String, dynamic>>? _drivers;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final drivers = await widget.load();
    if (!mounted) return;
    setState(() {
      _drivers = drivers;
      _loading = false;
    });
  }

  Future<void> _remove(Map<String, dynamic> driver) async {
    final removed = await widget.remove('${driver['id']}');
    if (!mounted) return;
    if (removed) {
      setState(() => _drivers?.remove(driver));
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(tr('Хатогӣ рӯй дод'))));
  }

  void _openTrip(Map<String, dynamic> trip) {
    AppRoute.push<void>(
      context,
      TripDetailScreen(
        trip: DriverRide.fromMap(trip).toMap(),
        passengerName: widget.passengerName,
        passengerPhone: widget.passengerPhone,
      ),
    );
  }

  Widget _message(String text) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 15,
          color: dkFg(AppColors.textSecondary),
        ),
      ),
    ),
  );

  Widget _driverCard(Map<String, dynamic> driver) {
    final trips = (driver['trips'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
    final person = Icon(
      AppIcons.person_rounded,
      color: dkFg(AppColors.primaryBlue),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: dkBg(AppColors.white),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(
            children: [
              ListTile(
                leading: UserAvatar(
                  url: '${driver['avatar_url'] ?? ''}',
                  fallback: person,
                  size: 44,
                ),
                title: Text(
                  '${driver['name'] ?? ''}',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    color: dkFg(AppColors.textPrimary),
                  ),
                ),
                subtitle: Align(
                  alignment: Alignment.centerLeft,
                  child: DriverRatingBadge(
                    rating: (driver['rating'] as num?)?.toDouble() ?? 0,
                    count: (driver['rating_count'] as num?)?.toInt() ?? 0,
                    color: dkFg(AppColors.textSecondary),
                  ),
                ),
                trailing: IconButton(
                  tooltip: tr('Нест кардан'),
                  onPressed: () => _remove(driver),
                  icon: Icon(
                    AppIcons.delete_outline_rounded,
                    color: dkFg(Colors.redAccent),
                  ),
                ),
              ),
              if (trips.isEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                  child: Text(
                    tr('Ҳоло эълони фаъол надорад'),
                    style: TextStyle(
                      fontSize: 13,
                      color: dkFg(AppColors.textSecondary),
                    ),
                  ),
                ),
              for (final trip in trips)
                ListTile(
                  title: Text(
                    '${tr('${trip['from_location']}')} → '
                    '${tr('${trip['to_location']}')}',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: dkFg(AppColors.textPrimary),
                    ),
                  ),
                  subtitle: Text(
                    '${_when(trip['departure_time'])} • '
                    '${tr('{price} сомонӣ', {'price': trip['price']})}',
                    style: TextStyle(color: dkFg(AppColors.textSecondary)),
                  ),
                  trailing: Icon(
                    AppIcons.chevron_right_rounded,
                    color: dkFg(AppColors.primaryBlue),
                  ),
                  onTap: () => _openTrip(trip),
                ),
            ],
          ),
        ),
      ),
    );
  }

  String _when(Object? value) {
    final time = DateTime.tryParse('$value');
    if (time == null) return '$value';
    String two(int number) => number.toString().padLeft(2, '0');
    return '${two(time.day)}.${two(time.month)} '
        '${two(time.hour)}:${two(time.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final drivers = _drivers;
    return Scaffold(
      backgroundColor: dkPage(AppColors.offWhite),
      appBar: AppBar(
        title: Text(tr('Ронандаҳои дӯстдошта')),
        backgroundColor: dkBg(AppColors.white),
        foregroundColor: dkFg(AppColors.textPrimary),
        elevation: 0,
      ),
      body: SnowBackdrop(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : drivers == null
            ? Center(
                child: TextButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh_rounded),
                  label: Text(tr('Аз нав кӯшиш кардан')),
                ),
              )
            : drivers.isEmpty
            ? _message(
                tr(
                  'Ҳоло ронандаи дӯстдошта надоред. Дар саҳифаи эълон ❤️-ро пахш кунед.',
                ),
              )
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  16,
                  16,
                  MediaQuery.paddingOf(context).bottom + 24,
                ),
                children: [for (final driver in drivers) _driverCard(driver)],
              ),
      ),
    );
  }
}

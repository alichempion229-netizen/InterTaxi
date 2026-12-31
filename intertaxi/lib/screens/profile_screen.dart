import 'package:intertaxi/theme/app_theme.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/snow_overlay.dart';
import 'package:intertaxi/app_icons.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import '../widgets/language_selector.dart';
import '../utils/app_route.dart';
import 'package:flutter/services.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_colors.dart';
import '../constants/app_constants.dart';
import '../l10n/app_localizations.dart';
import '../models/intertaxi_models.dart';
import '../screens/driver_earnings_screen.dart';
import '../screens/favorite_drivers_screen.dart';
import '../widgets/about_app_sheet.dart';
import '../widgets/city_selection_modal.dart';
import '../widgets/delete_account_tile.dart';
import '../widgets/privacy_policy_tile.dart';
import '../widgets/profile_edit_sheet.dart';

/// InterTaxi Profile Screen
/// Self-contained profile tab: a tappable user card (edit name & phone via
/// SharedPreferences) and menu entries that open lightweight bottom sheets
/// for trip history, favorite locations, settings and app info.
class ProfileScreen extends StatefulWidget {
  final String initialName;
  final String initialPhone;

  const ProfileScreen({
    super.key,
    this.initialName = '',
    this.initialPhone = '',
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  String _displayName = '';
  String _displayPhone = '';
  String _gender = '';
  String _birthYear = '';
  String _role = '';
  String _avatarPath = '';
  String _carBrand = '';
  String _carModel = '';
  String _carColor = '';
  String _plateNumber = '';

  /// Whether the file at [_avatarPath] actually exists — checked
  /// asynchronously so the UI thread never blocks on disk I/O.
  bool _avatarExists = false;

  @override
  void initState() {
    super.initState();
    _displayName = widget.initialName;
    _displayPhone = widget.initialPhone;
    // Defer the storage read until after the first frame so the screen
    // renders instantly instead of waiting on the plugin channel round-trip.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadProfile();
      });
    });
  }

  Future<void> _loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final path = prefs.getString(kUserAvatarPathKey) ?? '';
    // Asynchronous file-existence check — never touches the UI thread.
    final exists = path.isNotEmpty && await File(path).exists();
    if (!mounted) return;
    setState(() {
      _displayName = prefs.getString('user_name') ?? widget.initialName;
      _displayPhone = prefs.getString('user_phone') ?? widget.initialPhone;
      _gender = prefs.getString('user_gender') ?? '';
      _birthYear = prefs.getString('user_birth_year') ?? '';
      _role = prefs.getString('user_role') ?? '';
      _carBrand = prefs.getString('driver_car_brand') ?? '';
      _carModel = prefs.getString('driver_car_model') ?? '';
      _carColor = prefs.getString('driver_car_color') ?? '';
      _plateNumber = prefs.getString('driver_plate_number') ?? '';
      _avatarPath = path;
      _avatarExists = exists;
    });
  }

  /// Human-readable role label for the stored `user_role` value.
  String get _roleLabel {
    switch (_role) {
      case 'driver':
        return 'Ронанда';
      case 'passenger':
        return 'Мусофир';
      default:
        return _role.isEmpty ? 'Мусофир' : _role;
    }
  }

  // ==================== HANDLERS ====================

  /// 1. Edit Profile — full name, phone, gender and birth year persisted
  /// to SharedPreferences.
  Future<void> _openEditProfile() async {
    final result = await showProfileEditSheet(
      context: context,
      currentName: _displayName,
      currentPhone: _displayPhone,
      currentGender: _gender,
      currentBirthYear: _birthYear,
      currentAvatarPath: _avatarPath,
    );
    if (result == null || !mounted) return;
    setState(() {
      _displayName = result.fullName;
      _displayPhone = result.phone;
      _gender = result.gender;
      _birthYear = result.birthYear;
      _avatarPath = result.avatarPath;
      _avatarExists = result.avatarPath.isNotEmpty;
    });
  }

  /// Lets the user pick a new avatar (gallery or camera). The picked file
  /// path is persisted by [pickAndSaveAvatar] and the UI updates via a
  /// single setState — all work stays asynchronous, nothing blocks.
  Future<void> _changeAvatar() async {
    final source = await showAvatarSourcePicker(context);
    if (source == null || !mounted) return;
    final path = await pickAndSaveAvatar(context: context, source: source);
    if (path == null || !mounted) return;
    setState(() {
      _avatarPath = path;
      _avatarExists = true;
    });
  }

  /// 2. Trip History — saved trips from local storage.
  Future<void> _openTripHistory() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _TripHistorySheet(isDriver: _role == 'driver'),
    );
  }

  void _openDriverEarnings() {
    AppRoute.push<void>(context, const DriverEarningsScreen());
  }

  /// 3. Favorite Locations — add / remove favorite cities.
  Future<void> _openFavorites() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _FavoritesSheet(),
    );
  }

  /// 4. Settings — notifications toggle, language selector, log out.
  Future<void> _openSettings() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const _SettingsSheet(),
    );
  }

  /// 5. About App — logo, version (v1.0.0) and description.
  Future<void> _openAbout() => showAboutAppSheet(context: context);

  /// Registration details sheet — read-only view of all stored fields.
  Future<void> _openDetails() {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => _DetailsSheet(
        fullName: _displayName,
        phone: _displayPhone,
        gender: _gender,
        birthYear: _birthYear,
        role: _roleLabel,
        carBrand: _carBrand,
        carModel: _carModel,
        carColor: _carColor,
        plateNumber: _plateNumber,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        AppConstants.screenPadding,
        AppConstants.screenPadding,
        AppConstants.screenPadding,
        76 + 14 + MediaQuery.of(context).padding.bottom + 12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 8),
          _buildUserCard(),
          const SizedBox(height: 24),
          _buildMenuCard(
            children: [
              _buildMenuTile(
                icon: AppIcons.badge_rounded,
                label: _role == 'driver'
                    ? tr('Маълумоти ронанда')
                    : tr('Маълумоти профил'),
                onTap: _openDetails,
              ),
              if (_role == 'driver') ...[
                _buildMenuDivider(),
                _buildMenuTile(
                  icon: AppIcons.payments_rounded,
                  label: tr('Даромад'),
                  onTap: _openDriverEarnings,
                ),
              ],
              _buildMenuDivider(),
              _buildMenuTile(
                icon: AppIcons.history_rounded,
                label: tr('Таърихи сафарҳо'),
                onTap: _openTripHistory,
              ),
              _buildMenuDivider(),
              _buildMenuTile(
                icon: AppIcons.favorite_rounded,
                label: tr('Манзалҳои дӯстдошта'),
                onTap: _openFavorites,
              ),
              if (_role != 'driver') ...[
                _buildMenuDivider(),
                _buildMenuTile(
                  icon: AppIcons.people_outline_rounded,
                  label: tr('Ронандаҳои дӯстдошта'),
                  onTap: () => AppRoute.push<void>(
                    context,
                    FavoriteDriversScreen(
                      passengerName: _displayName,
                      passengerPhone: _displayPhone,
                    ),
                  ),
                ),
              ],
              _buildMenuDivider(),
              _buildMenuTile(
                icon: AppIcons.settings_rounded,
                label: tr('Танзимот'),
                onTap: _openSettings,
              ),
              _buildMenuDivider(),
              _buildMenuTile(
                icon: AppIcons.info_rounded,
                label: tr('Дар бораи барнома'),
                onTap: _openAbout,
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  /// Premium gradient header card: user avatar, name, phone and detail
  /// chips on a primary-blue gradient with a soft glow shadow. Tapping it
  /// opens the async profile edit sheet.
  Widget _buildUserCard() {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [dkCard(Color(0xFF0052CC)), dkCard(Color(0xFF0066FF)), dkCard(Color(0xFF4D94FF))],
        ),
        boxShadow: [
          BoxShadow(
            color: dkShadow(const Color(0xFF0066FF)).withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            // Decorative translucent circles for depth.
            Positioned(
              top: -48,
              right: -36,
              child: Container(
                width: 150,
                height: 150,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dkBg(Colors.white.withValues(alpha: 0.08)),
                ),
              ),
            ),
            Positioned(
              bottom: -60,
              right: 56,
              child: Container(
                width: 130,
                height: 130,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: dkBg(Colors.white.withValues(alpha: 0.06)),
                ),
              ),
            ),
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: _openEditProfile,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      _buildAvatar(),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Name — strongest hierarchy level.
                            Text(
                              _displayName,
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                                color: dkFg(Colors.white),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            // Role — quiet supporting label.
                            Text(
                              tr(_roleLabel),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: dkFg(Colors.white.withValues(alpha: 0.7)),
                              ),
                            ),
                            const SizedBox(height: 6),
                            // Phone — clearly readable secondary info.
                            Row(
                              children: [
                                Icon(
                                  AppIcons.phone_rounded,
                                  size: 14,
                                  color: dkFg(Colors.white.withValues(alpha: 0.85)),
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    _displayPhone,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                      color: dkFg(Colors.white.withValues(
                                        alpha: 0.85,
                                      )),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              children: [
                                _buildDetailChip(
                                  icon: _gender == 'Мард'
                                      ? AppIcons.male_rounded
                                      : _gender == 'Зан'
                                      ? AppIcons.female_rounded
                                      : AppIcons.person_outline_rounded,
                                  label: _gender.isEmpty ? tr('Ҷинс —') : tr(_gender),
                                ),
                                _buildDetailChip(
                                  icon: AppIcons.cake_rounded,
                                  label: _birthYear.isEmpty
                                      ? tr('Соли таваллуд —')
                                      : _birthYear,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // Edit affordance as a soft circular glass button.
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dkBg(Colors.white.withValues(alpha: 0.2)),
                        ),
                        child: Icon(
                          AppIcons.edit_rounded,
                          size: 18,
                          color: dkFg(Colors.white),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Profile avatar: shows the picked photo inside a [CircleAvatar] with a
  /// default person-icon fallback. A clean white ring and glassy camera
  /// badge make it pop on the gradient card. Tapping it opens the async
  /// gallery / camera picker; the change is persisted under
  /// `user_avatar_path`.
  Widget _buildAvatar() {
    final hasAvatar = _avatarExists && _avatarPath.isNotEmpty;
    return GestureDetector(
      onTap: _changeAvatar,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // White ring around the avatar for contrast on the gradient.
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: dkBg(Colors.white),
              shape: BoxShape.circle,
            ),
            child: CircleAvatar(
              radius: 32,
              backgroundColor: dkBg(Colors.white.withValues(alpha: 0.25)),
              backgroundImage: hasAvatar ? FileImage(File(_avatarPath)) : null,
              // Graceful fallback to the icon if the file vanished.
              onBackgroundImageError: hasAvatar ? (_, __) {} : null,
              child: hasAvatar
                  ? null
                  : Icon(
                      AppIcons.person_rounded,
                      size: 36,
                      color: dkFg(Colors.white),
                    ),
            ),
          ),
          Positioned(
            right: -2,
            bottom: -2,
            child: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: dkBg(Colors.white),
                shape: BoxShape.circle,
                border: Border.all(color: dkEdge(Color(0xFF0066FF)), width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.15),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(
                AppIcons.photo_camera_rounded,
                size: 14,
                color: dkFg(Color(0xFF0066FF)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Translucent white chip shown under the phone (gender, birth year) —
  /// styled for the gradient header card.
  Widget _buildDetailChip({required IconData icon, required String label}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: dkBg(Colors.white.withValues(alpha: 0.18)),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: dkEdge(Colors.white.withValues(alpha: 0.15)),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: dkFg(Colors.white)),
          const SizedBox(width: 5),
          // Shrinks only when a long translation would overflow.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: dkFg(Colors.white),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Premium grouped menu card: all navigation entries live in a single
  /// rounded white container with soft shadow and inset dividers.
  Widget _buildMenuCard({required List<Widget> children}) {
    return Container(
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(children: children),
    );
  }

  /// Hairline divider between menu tiles, inset past the icon tile so it
  /// aligns with the labels.
  Widget _buildMenuDivider() {
    if (ModalRoute.of(context)?.isCurrent == false) {
      return const SizedBox.shrink();
    }
    return Divider(
      height: 1,
      thickness: 1,
      indent: 72,
      endIndent: 16,
      color: dkLineN(Colors.grey[100]),
    );
  }

  /// One tappable menu row: rounded tinted icon tile, clear label and a
  /// modern chevron trailing icon. Wrapped in [Material] so the ripple
  /// splash stays inside the card's rounded corners.
  Widget _buildMenuTile({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final readableLabel = AppLocalizations.translate(label);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        splashColor: const Color(0xFF0066FF).withValues(alpha: 0.06),
        highlightColor: const Color(0xFF0066FF).withValues(alpha: 0.04),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: dkBg(const Color(0xFF0066FF).withValues(alpha: 0.08)),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 22, color: dkFg(Color(0xFF0066FF))),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  readableLabel,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: dkFg(Colors.black87),
                  ),
                ),
              ),
              Icon(
                AppIcons.chevron_right_rounded,
                size: 22,
                color: dkFg(Colors.grey),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet: read-only view of all stored registration details
/// (name, phone, gender, birth year and role).
class _DetailsSheet extends StatelessWidget {
  final String fullName;
  final String phone;
  final String gender;
  final String birthYear;
  final String role;
  final String carBrand;
  final String carModel;
  final String carColor;
  final String plateNumber;

  const _DetailsSheet({
    required this.fullName,
    required this.phone,
    required this.gender,
    required this.birthYear,
    required this.role,
    required this.carBrand,
    required this.carModel,
    required this.carColor,
    required this.plateNumber,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      decoration: BoxDecoration(
        color: dkPopup(AppColors.white),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: dkBg(AppColors.gray300),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(AppConstants.screenPadding),
            child: Text(
              tr('Маълумоти профил'),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: dkFg(AppColors.textPrimary),
              ),
            ),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: EdgeInsets.fromLTRB(
                AppConstants.screenPadding,
                0,
                AppConstants.screenPadding,
                MediaQuery.of(context).padding.bottom + 16,
              ),
              children: [
                _buildDetailRow(
                  AppIcons.person_rounded,
                  tr('Ному насаб'),
                  fullName,
                ),
                _buildDetailRow(
                  AppIcons.phone_rounded,
                  tr('Рақами телефон'),
                  phone,
                ),
                _buildDetailRow(
                  AppIcons.wc_rounded,
                  tr('Ҷинс'),
                  gender.isEmpty ? '—' : tr(gender),
                ),
                _buildDetailRow(
                  AppIcons.cake_rounded,
                  tr('Соли таваллуд'),
                  birthYear.isEmpty ? '—' : birthYear,
                ),
                _buildDetailRow(AppIcons.work_rounded, tr('Нақш'), tr(role)),
                if (role == 'Ронанда') ...[
                  _buildDetailRow(
                    AppIcons.directions_car_rounded,
                    tr('Маркаи мошин'),
                    carBrand,
                  ),
                  _buildDetailRow(
                    AppIcons.drive_file_rename_outline_rounded,
                    tr('Модели мошин'),
                    carModel,
                  ),
                  _buildDetailRow(
                    AppIcons.palette_rounded,
                    tr('Ранги мошин'),
                    tr(carColor),
                  ),
                  _buildDetailRow(
                    AppIcons.pin_rounded,
                    tr('Рақами давлатӣ'),
                    plateNumber,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(IconData icon, String label, String value) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dkBg(AppColors.offWhite),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dkEdge(AppColors.cardBorder)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: dkFg(AppColors.primaryBlue)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppLocalizations.translate(label),
                  style: TextStyle(
                    fontSize: 12,
                    color: dkFg(AppColors.textTertiary),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value.isEmpty ? '—' : value,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: dkFg(AppColors.textPrimary),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet: trip history read from local storage (real persisted data
/// via [loadOrders]). Shows an empty state when no trips exist yet.
class _TripHistorySheet extends StatefulWidget {
  final bool isDriver;

  const _TripHistorySheet({required this.isDriver});

  @override
  State<_TripHistorySheet> createState() => _TripHistorySheetState();
}

class _TripHistorySheetState extends State<_TripHistorySheet> {
  List<Order> _trips = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadTrips();
      });
    });
  }

  Future<void> _loadTrips() async {
    setState(() => _isLoading = true);
    try {
      final orders = await _loadHistoryOrders();
      if (!mounted) return;
      setState(() {
        _trips = orders.reversed.toList(); // newest first
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _isLoading = false);
    }
  }

  Future<List<Order>> _loadHistoryOrders() async {
    if (!widget.isDriver) return loadOrders();
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('driver_trip_history');
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List)
          .cast<Map<String, dynamic>>()
          .map(Order.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _deleteTrip(Order trip) async {
    if (widget.isDriver) {
      await deleteDriverTripHistory(trip.id);
    } else {
      await deleteOrder(trip.id);
    }
    await _loadTrips();
  }

  Future<void> _clearHistory() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Таърихи сафарҳо тоза карда шавад?')),
        content: Text(tr('Таърихи захирашуда аз ин телефон нест мешавад.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Бекор кардан')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(tr('Delete')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await deleteAllDriverTripHistory();
    await _loadTrips();
  }

  String _formatDate(String iso) {
    final d = DateTime.tryParse(iso);
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.day)}.${two(d.month)}.${d.year} • ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: BoxDecoration(
        color: dkPopup(AppColors.white),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: dkBg(AppColors.gray300),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppConstants.screenPadding),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Таърихи сафарҳо'),
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: dkFg(AppColors.textPrimary),
                    ),
                  ),
                ),
                if (widget.isDriver && _trips.isNotEmpty)
                  IconButton(
                    onPressed: _clearHistory,
                    tooltip: tr('Тоза кардани таърих'),
                    icon: Icon(
                      AppIcons.delete_outline_rounded,
                      color: dkFg(AppColors.error),
                    ),
                  ),
              ],
            ),
          ),
          Flexible(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: dkFg(AppColors.primaryBlue)),
      );
    }
    if (_trips.isEmpty) {
      return ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.all(AppConstants.screenPadding),
            child: Column(
              children: [
                Icon(
                  AppIcons.history_rounded,
                  size: 56,
                  color: dkFgN(Colors.grey[400]),
                ),
                const SizedBox(height: 12),
                Text(
                  tr('Ҳоло сафарҳо вуҷуд надоранд'),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: dkFg(AppColors.textPrimary),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('Таърихи сафарҳои шумо дар ин ҷо нишон дода мешавад'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: dkFgN(Colors.grey[600])),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(
        AppConstants.screenPadding,
        0,
        AppConstants.screenPadding,
        MediaQuery.of(context).padding.bottom + 16,
      ),
      itemCount: _trips.length,
      itemBuilder: (context, index) => _buildTripCard(_trips[index]),
    );
  }

  Widget _buildTripCard(Order trip) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dkBg(AppColors.offWhite),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dkEdge(AppColors.cardBorder)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                AppIcons.trip_origin_rounded,
                size: 14,
                color: dkFg(AppColors.success),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(trip.fromLocation),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: dkFg(AppColors.textPrimary),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Icon(
                AppIcons.location_on_rounded,
                size: 14,
                color: dkFg(AppColors.error),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tr(trip.toLocation),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: dkFg(AppColors.textPrimary),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                trip.price,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: dkFg(AppColors.primaryBlue),
                ),
              ),
              const SizedBox(width: 12),
              Text(
                tr('{seats} ҷой', {'seats': trip.seats}),
                style: TextStyle(
                  fontSize: 12,
                  color: dkFg(AppColors.textSecondary),
                ),
              ),
              const Spacer(),
              Text(
                _formatDate(trip.createdAt),
                style: TextStyle(
                  fontSize: 11,
                  color: dkFg(AppColors.textTertiary),
                ),
              ),
              IconButton(
                onPressed: () => _deleteTrip(trip),
                tooltip: tr('Нест кардан'),
                icon: Icon(
                  AppIcons.delete_outline_rounded,
                  size: 19,
                  color: dkFg(AppColors.error),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Bottom sheet: favorite cities persisted under `favorite_locations`.
/// Cities are added via the existing city picker (10 Tajik cities) and
/// removed with the delete icon.
class _FavoritesSheet extends StatefulWidget {
  const _FavoritesSheet();

  @override
  State<_FavoritesSheet> createState() => _FavoritesSheetState();
}

class _FavoritesSheetState extends State<_FavoritesSheet> {
  static const String _favoritesKey = 'favorite_locations';

  List<String> _favorites = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadFavorites();
      });
    });
  }

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_favoritesKey);
    if (!mounted) return;
    setState(() {
      _favorites = _decodeFavorites(raw);
      _isLoading = false;
    });
  }

  List<String> _decodeFavorites(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      return (jsonDecode(raw) as List).cast<String>();
    } catch (_) {
      return []; // corrupted storage — start fresh
    }
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_favoritesKey, jsonEncode(_favorites));
  }

  Future<void> _addFavorite() async {
    final available = tajikCities
        .where((c) => !_favorites.contains(c))
        .toList();
    if (available.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr('Ҳамаи шаҳрҳо аллакай илова шудаанд')),
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }
    final city = await showCitySelectionSheet(
      context: context,
      title: tr('Илова кардани шаҳр'),
      cities: available,
    );
    if (city == null || !mounted) return;
    setState(() => _favorites.add(city));
    await _persist();
  }

  Future<void> _removeFavorite(String city) async {
    setState(() => _favorites.remove(city));
    await _persist();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.7,
      ),
      decoration: BoxDecoration(
        color: dkPopup(AppColors.white),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: dkBg(AppColors.gray300),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.all(AppConstants.screenPadding),
            child: Text(
              tr('Манзалҳои дӯстдошта'),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w700,
                color: dkFg(AppColors.textPrimary),
              ),
            ),
          ),
          Flexible(child: _buildBody()),
        ],
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return Center(
        child: CircularProgressIndicator(color: dkFg(AppColors.primaryBlue)),
      );
    }
    return ListView(
      shrinkWrap: true,
      padding: EdgeInsets.fromLTRB(
        AppConstants.screenPadding,
        0,
        AppConstants.screenPadding,
        MediaQuery.of(context).padding.bottom + 16,
      ),
      children: [
        _buildAddTile(),
        if (_favorites.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              children: [
                Icon(
                  AppIcons.favorite_rounded,
                  size: 48,
                  color: dkFgN(Colors.grey[400]),
                ),
                const SizedBox(height: 8),
                Text(
                  tr('Ҳанӯз шаҳре илова нашудааст'),
                  style: TextStyle(fontSize: 13, color: dkFgN(Colors.grey[600])),
                ),
              ],
            ),
          )
        else
          ..._favorites.map(_buildFavoriteTile),
      ],
    );
  }

  Widget _buildAddTile() {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: dkBg(AppColors.lightBlue),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ListTile(
        onTap: _addFavorite,
        leading: Icon(
          AppIcons.add_circle_rounded,
          color: dkFg(AppColors.primaryBlue),
        ),
        title: Text(
          tr('Илова кардани шаҳр'),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: dkFg(AppColors.primaryBlue),
          ),
        ),
      ),
    );
  }

  Widget _buildFavoriteTile(String city) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: dkBg(AppColors.offWhite),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: dkEdge(AppColors.cardBorder)),
      ),
      child: ListTile(
        leading: Icon(
          AppIcons.location_on_rounded,
          size: 20,
          color: dkFg(AppColors.primaryBlue),
        ),
        title: Text(
          tr(city),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: dkFg(AppColors.textPrimary),
          ),
        ),
        trailing: IconButton(
          onPressed: () => _removeFavorite(city),
          icon: Icon(
            AppIcons.delete_outline_rounded,
            size: 20,
            color: dkFg(AppColors.error),
          ),
          tooltip: tr('Тоза кардан'),
        ),
      ),
    );
  }
}

/// Bottom sheet: notifications toggle, app language selection (Tajik /
/// Russian) and log out. Log out clears the persisted session and returns
/// the app to the splash / registration flow.
class _SettingsSheet extends StatefulWidget {
  const _SettingsSheet();

  @override
  State<_SettingsSheet> createState() => _SettingsSheetState();
}

class _SettingsSheetState extends State<_SettingsSheet> {
  static const String _notificationsKey = 'notifications_enabled';

  bool _notificationsEnabled = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadSettings();
      });
    });
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _notificationsEnabled = prefs.getBool(_notificationsKey) ?? true;
    });
  }

  Future<void> _toggleNotifications(bool value) async {
    setState(() => _notificationsEnabled = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_notificationsKey, value);
  }

  Future<void> _logout() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Баромадан')),
        content: Text(tr('Шумо дар ҳақиқат аз аккаунт баромадан мехоҳед?')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Бекор')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              tr('Баромадан'),
              style: TextStyle(color: dkFg(AppColors.error)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    try {
      await FirebaseAuth.instance.signOut();
    } catch (_) {
      // Firebase may be unavailable on platforms without native configuration.
    }

    // Clear ALL persisted app data — the entire SharedPreferences store —
    // so the app starts completely fresh on the next launch with no cached
    // user info, routes, orders, favorites, or settings.
    final prefs = await SharedPreferences.getInstance();
    await AppLocalizations.clearPreferences(prefs);
    await prefs.remove('welcome_back_shown');

    if (!mounted) return;
    // Dismiss the settings sheet first, then fully close the app.
    // SystemNavigator.pop() finishes the root activity on Android, so
    // unlike pushing the SplashScreen the application process is
    // terminated and it does not stay in the background.
    Navigator.pop(context); // close the settings sheet
    SystemNavigator.pop(); // close the app entirely
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.75,
      ),
      decoration: BoxDecoration(
        color: dkPopup(AppColors.white),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: SingleChildScrollView(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).padding.bottom + 8,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: 12),
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: dkBg(AppColors.gray300),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppConstants.screenPadding),
              child: NeonFrame(radius: 16, child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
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
                  tr('Танзимот'),
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: dkFg(AppColors.textPrimary),
                  ),
                ),
              )),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SettingsEntrance(
                    order: 0,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SettingsLabel(tr('Забони барнома')),
                        const NeonFrame(radius: 28, child: LanguageSelector()),
                      ],
                    ),
                  ),
                  const SizedBox(height: 22),
                  SettingsEntrance(
                    order: 1,
                    child: NeonFrame(radius: 24, child: SettingsCard(
                      children: [
                        SwitchListTile(
                          value: _notificationsEnabled,
                          onChanged: _toggleNotifications,
                          secondary: Icon(
                            AppIcons.notifications_rounded,
                            color: dkFg(AppColors.primaryBlue),
                          ),
                          title: Text(
                            tr('Хабарномаҳо'),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                              color: dkFg(AppColors.textPrimary),
                            ),
                          ),
                        ),
                        const SnowSwitch(),
                        const ThemeSwitch(),
                      ],
                    )),
                  ),
                  const SizedBox(height: 14),
                  SettingsEntrance(
                    order: 2,
                    child: NeonFrame(radius: 24, child: SettingsCard(
                      children: [
                        const PrivacyPolicyTile(),
                        ListTile(
                          onTap: _logout,
                          leading: Icon(
                            AppIcons.logout_rounded,
                            color: dkFg(AppColors.error),
                          ),
                          title: Text(
                            tr('Баромадан'),
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: dkFg(AppColors.error),
                            ),
                          ),
                        ),
                        const DeleteAccountTile(),
                      ],
                    )),
                  ),
                ],
              ),
            ),
            Padding(
              padding: EdgeInsets.only(top: 8),
              child: Center(
                child: Text(
                  'InterTaxi • v1.0.0',
                  style: TextStyle(fontSize: 12, color: dkFg(AppColors.textTertiary)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

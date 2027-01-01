import 'user_avatar.dart';
import 'driver_rating_badge.dart';
import 'women_families.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:io';

import 'package:intertaxi/app_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/light_glass_theme.dart';
import '../models/driver_ride_model.dart';
import '../services/api_service.dart';

/// Passenger search result card for a driver's announced ride.
class DriverRideCard extends StatefulWidget {
  final DriverRide ride;
  final String searchFrom;
  final String searchTo;

  /// Called when the card or the details action is tapped.
  final VoidCallback? onTap;

  const DriverRideCard({
    super.key,
    required this.ride,
    required this.searchFrom,
    required this.searchTo,
    this.onTap,
  });

  @override
  State<DriverRideCard> createState() => _DriverRideCardState();
}

class _DriverRideCardState extends State<DriverRideCard> {
  bool _cardPressed = false;
  bool _selectPressed = false;
  String? _localAvatarPath;

  @override
  void initState() {
    super.initState();
    _loadLocalAvatar();
  }

  Future<void> _loadLocalAvatar() async {
    final prefs = await SharedPreferences.getInstance();
    final ownPhone = (prefs.getString('user_phone') ?? '')
        .replaceAll(RegExp(r'\D'), '');
    final ridePhone = widget.ride.driverPhone.replaceAll(RegExp(r'\D'), '');
    final path = prefs.getString('user_avatar_path') ?? '';
    if (ownPhone.isNotEmpty && ownPhone == ridePhone && path.isNotEmpty &&
        await File(path).exists() && mounted) {
      setState(() => _localAvatarPath = path);
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = widget.ride.route.isNotEmpty
        ? widget.ride.route.first
        : widget.searchFrom;
    final to = widget.ride.route.length > 1
        ? widget.ride.route.last
        : widget.searchTo;

    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Listener(
          onPointerDown: (_) => setState(() => _cardPressed = true),
          onPointerUp: (_) => setState(() => _cardPressed = false),
          onPointerCancel: (_) => setState(() => _cardPressed = false),
          child: AnimatedScale(
            scale: _cardPressed ? 0.98 : 1,
            duration: const Duration(milliseconds: 120),
            curve: Curves.easeOut,
            child: Material(
              color: dkBg(Colors.white),
              borderRadius: BorderRadius.circular(24),
              child: InkWell(
                onTap: () {
                  HapticFeedback.selectionClick();
                  widget.onTap?.call();
                },
                splashColor: Colors.transparent,
                highlightColor: Colors.transparent,
                borderRadius: BorderRadius.circular(24),
                child: Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: dkBg(Colors.white),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: dkEdge(LightGlassColors.glassBorderSubtle),
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.06),
                        blurRadius: 14,
                        offset: const Offset(0, 6),
                      ),
                    ],
                  ),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildRoute(from, to),
                              if (widget.ride.wholeFrom.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  tr('Дар роҳи {from} → {to}', {
                                    'from': tr(widget.ride.wholeFrom),
                                    'to': tr(widget.ride.wholeTo),
                                  }),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: dkFg(LightGlassColors.primaryBlue),
                                  ),
                                ),
                              ],
                              if (widget.ride.womenFamilies) ...[
                                const SizedBox(height: 6),
                                const WomenFamiliesBadge(),
                              ],
                              if (widget.ride.parcelPrice > 0) ...[
                                const SizedBox(height: 6),
                                Text(
                                  tr('Посылка: {description}', {
                                    'description': tr('{price} сомонӣ', {
                                      'price': widget.ride.parcelPrice,
                                    }),
                                  }),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: dkFg(LightGlassColors.primaryBlue),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              _buildInfoRow(),
                              const SizedBox(height: 8),
                              _buildDriverRow(),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 96,
                          child: Column(
                            children: [
                              if (widget.ride.durationMinutes > 0)
                                _buildDurationBadge(),
                              const Spacer(),
                              _buildSelectButton(),
                            ],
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
      ),
    );
  }
  Widget _buildRoute(String from, String to) {
    return SizedBox(
      height: 58,
      child: Stack(
        children: [
          Positioned(
            left: 5.5,
            top: 13,
            bottom: 13,
            child: Container(width: 1, color: dkBg(LightGlassColors.divider)),
          ),
          _routeRow(from, LightGlassColors.success, 0),
          _routeRow(to, LightGlassColors.warning, 32),
          Positioned(
            left: 18,
            right: 0,
            top: 21,
            height: 16,
            child: Row(
              children: [
                Expanded(child: Divider(height: 1, color: dkLine(LightGlassColors.divider))),
                Padding(
                  padding: EdgeInsets.symmetric(horizontal: 5),
                  child: Icon(Icons.directions_car_outlined, size: 16, color: dkFg(LightGlassColors.textMuted)),
                ),
                Expanded(child: Divider(height: 1, color: dkLine(LightGlassColors.divider))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _routeRow(String city, Color dotColor, double top) {
    return Positioned(
      left: 0,
      right: 0,
      top: top,
      height: 26,
      child: Row(
        children: [
          SizedBox(
            width: 12,
            height: 26,
            child: Center(child: _routeDot(dotColor)),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                tr(city),
                maxLines: 1,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: dkFg(LightGlassColors.textPrimary)),
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _routeDot(Color color) {
    return Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(
        color: dkBg(color),
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: dkShadow(color.withValues(alpha: 0.22)),
            blurRadius: 9,
            spreadRadius: 3,
          ),
        ],
      ),
    );
  }

  Widget _buildInfoRow() {
    return Row(
      children: [
        Expanded(child: _infoChip(AppIcons.sell_outlined, tr('Нархи як ҷой:'), tr('{fullRoutePrice} сомонӣ', {'fullRoutePrice': widget.ride.fullRoutePrice}))),
        const SizedBox(width: 8),
        Expanded(child: _infoChip(AppIcons.people_outline_rounded, tr('Озод:'), tr('{availableSeats} ҷой', {'availableSeats': widget.ride.availableSeats}))),
      ],
    );
  }
  Widget _infoChip(IconData icon, String label, String value) {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: dkBg(LightGlassColors.surfaceTint), borderRadius: BorderRadius.circular(14)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(label, maxLines: 1, style: TextStyle(fontSize: 11, color: dkFg(LightGlassColors.textMuted))),
          ),
          const SizedBox(height: 1),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 16, color: dkFg(LightGlassColors.primaryBlue)),
                  const SizedBox(width: 4),
                  Text(value, maxLines: 1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: dkFg(LightGlassColors.textPrimary))),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
  Widget _buildDriverRow() {
    final carPhoto = widget.ride.carPhotoThumbs.firstWhere(
      (photo) => photo.isNotEmpty,
      orElse: () => widget.ride.carPhotos.firstWhere(
        (photo) => photo.isNotEmpty,
        orElse: () => '',
      ),
    );
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(color: dkBg(LightGlassColors.lightBlue), shape: BoxShape.circle),
          child: UserAvatar(
            url: widget.ride.driverAvatarUrl,
            size: 36,
            // Without a driver picture, show the car, then a person icon.
            fallback: _localAvatarPath != null
                ? ClipOval(
                    child: Image.file(File(_localAvatarPath!), width: 36, height: 36, fit: BoxFit.cover),
                  )
                : carPhoto.isNotEmpty
                ? ClipOval(
                    child: Image.network(
                      ApiService.resolvePhotoUrl(carPhoto),
                      width: 36,
                      height: 36,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        AppIcons.directions_car_rounded,
                        size: 20,
                        color: dkFg(LightGlassColors.primaryBlue),
                      ),
                    ),
                  )
                : Icon(AppIcons.person_rounded, size: 20, color: dkFg(LightGlassColors.primaryBlue)),
          ),
        ),
        const SizedBox(width: 7),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(widget.ride.driverName.isEmpty ? tr('Ронанда') : widget.ride.driverName, maxLines: 1, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: dkFg(LightGlassColors.textPrimary))),
              ),
              const SizedBox(height: 1),
              DriverRatingBadge(
                rating: widget.ride.driverRating,
                count: widget.ride.driverRatingCount,
                color: dkFg(LightGlassColors.textSecondary),
              ),
            ],
          ),
        ),
      ],
    );
  }
  Widget _buildDurationBadge() {
    return Container(
      width: 76,
      height: 76,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: dkBg(LightGlassColors.lightBlue),
        shape: BoxShape.circle,
        border: Border.all(color: dkLine(LightGlassColors.glassBorderSubtle), width: 2),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            AppIcons.schedule_rounded,
            size: 16,
            color: dkFg(LightGlassColors.primaryBlue),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              tr('Давомнокӣ:'),
              style: TextStyle(
                fontSize: 9,
                color: dkFg(LightGlassColors.textMuted),
              ),
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              widget.ride.durationLabel,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: dkFg(LightGlassColors.textPrimary),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectButton() {
    return Listener(
      onPointerDown: (_) => setState(() => _selectPressed = true),
      onPointerUp: (_) => setState(() => _selectPressed = false),
      onPointerCancel: (_) => setState(() => _selectPressed = false),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedScale(
            scale: _selectPressed ? 0.92 : 1,
            duration: const Duration(milliseconds: 90),
            curve: Curves.easeOut,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: dkBg(LightGlassColors.primaryBlue),
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: dkShadow(LightGlassColors.primaryBlue.withValues(alpha: 0.30)),
                    blurRadius: 12,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Center(
                child: AnimatedSlide(
                  offset: _selectPressed ? const Offset(0.05, 0) : Offset.zero,
                  duration: const Duration(milliseconds: 90),
                  curve: Curves.easeOut,
                  child: Icon(AppIcons.arrow_forward_rounded, size: 26, color: dkOn(Colors.white)),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              tr('ИНТИХОБ КАРДАН'),
              textAlign: TextAlign.center,
              maxLines: 1,
              style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: dkFg(LightGlassColors.primaryBlue)),
            ),
          ),
        ],
      ),
    );
  }
}

class DriverRideCardSkeletonList extends StatefulWidget {
  final int itemCount;
  final bool animate;

  const DriverRideCardSkeletonList({
    super.key,
    this.itemCount = 2,
    this.animate = true,
  });

  @override
  State<DriverRideCardSkeletonList> createState() =>
      _DriverRideCardSkeletonListState();
}

class _DriverRideCardSkeletonListState
    extends State<DriverRideCardSkeletonList>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool? _reducedMotion;
  bool _isAnimating = false;

  void _syncAnimation() {
    final shouldAnimate = widget.animate && _reducedMotion != true;
    if (_isAnimating == shouldAnimate) return;
    _isAnimating = shouldAnimate;
    if (shouldAnimate) {
      _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reducedMotion = MediaQuery.disableAnimationsOf(context);
    _syncAnimation();
  }

  @override
  void didUpdateWidget(covariant DriverRideCardSkeletonList oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildSkeletons(double? progress) => Column(
    children: List.generate(
      widget.itemCount,
      (index) => Padding(
        padding: EdgeInsets.only(
          bottom: index == widget.itemCount - 1 ? 0 : 12,
        ),
        child: DriverRideCardSkeleton(progress: progress),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: tr('Натиҷаҳои ҷустуҷӯ бор шуда истодаанд'),
      liveRegion: true,
      child: !_isAnimating
          ? _buildSkeletons(null)
          : AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => _buildSkeletons(_controller.value),
            ),
    );
  }
}

class DriverRideCardSkeleton extends StatelessWidget {
  final double? progress;

  const DriverRideCardSkeleton({super.key, required this.progress});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: dkEdge(LightGlassColors.glassBorderSubtle)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SkeletonRoute(progress: progress),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _SkeletonInfo(progress: progress)),
                      const SizedBox(width: 8),
                      Expanded(child: _SkeletonInfo(progress: progress)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      _SkeletonBlock(
                        progress: progress,
                        width: 36,
                        height: 36,
                        radius: 18,
                      ),
                      const SizedBox(width: 7),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _SkeletonBlock(
                              progress: progress,
                              width: 92,
                              height: 12,
                              radius: 5,
                            ),
                            const SizedBox(height: 4),
                            _SkeletonBlock(
                              progress: progress,
                              width: 124,
                              height: 10,
                              radius: 5,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 96,
              child: Column(
                children: [
                  _SkeletonDuration(progress: progress),
                  const Spacer(),
                  _SkeletonBlock(
                    progress: progress,
                    width: 60,
                    height: 60,
                    radius: 30,
                  ),
                  const SizedBox(height: 6),
                  _SkeletonBlock(
                    progress: progress,
                    width: 58,
                    height: 8,
                    radius: 5,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _SkeletonRoute extends StatelessWidget {
  final double? progress;

  const _SkeletonRoute({required this.progress});

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 58,
    child: Stack(
      children: [
        Positioned(
          left: 5.5,
          top: 13,
          bottom: 13,
          child: Container(width: 1, color: dkBg(LightGlassColors.divider)),
        ),
        _row(top: 0, width: 92),
        _row(top: 32, width: 72),
        Positioned(
          left: 18,
          right: 0,
          top: 21,
          height: 16,
          child: Row(
            children: [
              Expanded(
                child: Divider(height: 1, color: dkLine(LightGlassColors.divider)),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 5),
                child: _SkeletonBlock(
                  progress: progress,
                  width: 16,
                  height: 16,
                  radius: 8,
                ),
              ),
              Expanded(
                child: Divider(height: 1, color: dkLine(LightGlassColors.divider)),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _row({required double top, required double width}) => Positioned(
    left: 0,
    right: 0,
    top: top,
    height: 26,
    child: Row(
      children: [
        _SkeletonBlock(
          progress: progress,
          width: 12,
          height: 12,
          radius: 6,
        ),
        const SizedBox(width: 7),
        _SkeletonBlock(
          progress: progress,
          width: width,
          height: 15,
          radius: 5,
        ),
      ],
    ),
  );
}

class _SkeletonInfo extends StatelessWidget {
  final double? progress;

  const _SkeletonInfo({required this.progress});

  @override
  Widget build(BuildContext context) => Container(
    height: 50,
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: dkBg(LightGlassColors.surfaceTint),
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _SkeletonBlock(
          progress: progress,
          width: 52,
          height: 8,
          radius: 4,
        ),
        const SizedBox(height: 3),
        Row(
          children: [
            _SkeletonBlock(
              progress: progress,
              width: 16,
              height: 16,
              radius: 8,
            ),
            const SizedBox(width: 4),
            _SkeletonBlock(
              progress: progress,
              width: 48,
              height: 11,
              radius: 5,
            ),
          ],
        ),
      ],
    ),
  );
}

class _SkeletonDuration extends StatelessWidget {
  final double? progress;

  const _SkeletonDuration({required this.progress});

  @override
  Widget build(BuildContext context) => Container(
    width: 76,
    height: 76,
    decoration: BoxDecoration(
      color: dkBg(LightGlassColors.lightBlue),
      shape: BoxShape.circle,
      border: Border.all(color: dkLine(LightGlassColors.glassBorderSubtle), width: 2),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        _SkeletonBlock(
          progress: progress,
          width: 16,
          height: 16,
          radius: 8,
        ),
        const SizedBox(height: 4),
        _SkeletonBlock(
          progress: progress,
          width: 48,
          height: 7,
          radius: 4,
        ),
        const SizedBox(height: 4),
        _SkeletonBlock(
          progress: progress,
          width: 36,
          height: 9,
          radius: 4,
        ),
      ],
    ),
  );
}

class _SkeletonBlock extends StatelessWidget {
  final double? progress;
  final double width;
  final double height;
  final double radius;

  const _SkeletonBlock({
    required this.progress,
    required this.width,
    required this.height,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final base = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: dkBg(Color(0xFFE8EDF3)),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
    if (progress == null) return base;
    final shift = -1.2 + progress! * 2.4;
    return ShaderMask(
      blendMode: BlendMode.srcATop,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment(shift, 0),
        end: Alignment(shift + 1.2, 0),
        colors: [
          dkCard(Color(0xFFE8EDF3)),
          dkCard(Color(0xFFF8FAFC)),
          dkCard(Color(0xFFE8EDF3)),
        ],
        stops: const [0.2, 0.5, 0.8],
      ).createShader(bounds),
      child: base,
    );
  }
}

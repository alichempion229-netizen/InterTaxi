import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:intertaxi/app_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../constants/light_glass_theme.dart';
import '../models/intertaxi_models.dart' show deleteDriverTripHistory;

import '../services/api_service.dart';
import '../services/socket_service.dart';

enum _EarningsPeriod { day, week, month, all }

class DriverEarningsScreen extends StatefulWidget {
  const DriverEarningsScreen({super.key});

  @override
  State<DriverEarningsScreen> createState() => _DriverEarningsScreenState();
}

class _DriverEarningsScreenState extends State<DriverEarningsScreen> {
  static const _ink = Color(0xFF172033);
  static const _muted = Color(0xFF738097);
  static const _blue = Color(0xFF1769E0);

  final List<Map<String, dynamic>> _rides = [];
  final Set<String> _deletingTripIds = {};
  StreamSubscription<Map<String, dynamic>>? _completionSubscription;
  _EarningsPeriod _period = _EarningsPeriod.day;
  int _total = 0;
  int _requestVersion = 0;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _completionSubscription = SocketService.instance.onTripCompleted.listen(
      (_) => _loadEarnings(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(const Duration(milliseconds: 500), () {
        if (mounted) _loadEarnings();
      });
    });
  }

  Future<void> _loadEarnings() async {
    if (!mounted) return;
    final requestVersion = ++_requestVersion;
    setState(() {
      _loading = true;
      _error = null;
    });
    final results = await Future.wait<Object?>([
      ApiService.fetchDriverEarnings(period: _period.name),
      _loadLocalEarnings(),
    ]);
    if (!mounted || requestVersion != _requestVersion) return;
    final response = results[0] as Map<String, dynamic>?;
    final localRows = results[1] as List<Map<String, dynamic>>;
    final trips = response?['trips'];
    final serverRows = trips is List
        ? trips.whereType<Map<String, dynamic>>().toList()
        : <Map<String, dynamic>>[];
    final serverTotal = int.tryParse(response?['total']?.toString() ?? '');
    final serverRowsTotal = serverRows.fold<int>(
      0,
      (sum, ride) => sum + _earningsFor(ride),
    );
    final serverResponseIsValid =
        response != null &&
        trips is List &&
        serverTotal != null &&
        serverRows.every(_isValidRide) &&
        serverRowsTotal == serverTotal;
    final rowsById = <String, Map<String, dynamic>>{};
    for (final ride in serverRows) {
      final id = ride['trip_id']?.toString() ?? ride['id']?.toString();
      if (id != null && id.isNotEmpty && _isValidRide(ride)) {
        rowsById[id] = ride;
      }
    }
    for (final ride in localRows) {
      final id = ride['trip_id']?.toString() ?? ride['id']?.toString();
      if (id != null &&
          id.isNotEmpty &&
          !rowsById.containsKey(id) &&
          _isInSelectedPeriod(ride) &&
          _isValidRide(ride)) {
        rowsById[id] = ride;
      }
    }
    final rows = rowsById.values.toList()
      ..sort((left, right) {
        final leftAt = _completedAt(left);
        final rightAt = _completedAt(right);
        if (leftAt == null) return rightAt == null ? 0 : 1;
        if (rightAt == null) return -1;
        return rightAt.compareTo(leftAt);
      });
    if (!serverResponseIsValid && rows.isEmpty) {
      setState(() {
        _loading = false;
        _error = tr('Даромадро бор карда натавонистем.');
      });
      return;
    }
    final total = rows.fold<int>(0, (sum, ride) => sum + _earningsFor(ride));
    setState(() {
      _loading = false;
      _rides
        ..clear()
        ..addAll(rows);
      _total = total;
    });
  }

  Future<List<Map<String, dynamic>>> _loadLocalEarnings() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString('driver_trip_history');
      if (raw == null || raw.isEmpty) return const [];
      final history = jsonDecode(raw);
      if (history is! List) return const [];
      return history.whereType<Map<String, dynamic>>().map((trip) {
        return <String, dynamic>{
          'id': trip['id'],
          'trip_id': trip['id'],
          'from_location': trip['from_location'] ?? trip['fromLocation'],
          'to_location': trip['to_location'] ?? trip['toLocation'],
          'seats': trip['completedSeats'],
          'earnings': trip['completedAmount'],
          'completed_at': trip['completedAt'],
        };
      }).toList();
    } catch (_) {
      return const [];
    }
  }

  bool _isValidRide(Map<String, dynamic> ride) {
    final amount = int.tryParse(ride['earnings']?.toString() ?? '');
    final seats = int.tryParse(ride['seats']?.toString() ?? '');
    return amount != null && amount >= 0 && seats != null && seats >= 0;
  }

  bool _isInSelectedPeriod(Map<String, dynamic> ride) {
    if (_period == _EarningsPeriod.all) return true;
    final value = ride['completed_at']?.toString();
    if (value == null || value.isEmpty) return false;
    final completedAt = DateTime.tryParse(value)?.toUtc().add(
      const Duration(hours: 5),
    );
    if (completedAt == null) return false;
    final now = DateTime.now().toUtc().add(const Duration(hours: 5));
    final today = DateTime(now.year, now.month, now.day);
    final start = switch (_period) {
      _EarningsPeriod.day => today,
      _EarningsPeriod.week => today.subtract(Duration(days: today.weekday - 1)),
      _EarningsPeriod.month => DateTime(now.year, now.month),
      _EarningsPeriod.all => null,
    };
    final end = switch (_period) {
      _EarningsPeriod.day => start?.add(const Duration(days: 1)),
      _EarningsPeriod.week => start?.add(const Duration(days: 7)),
      _EarningsPeriod.month => DateTime(now.year, now.month + 1),
      _EarningsPeriod.all => null,
    };
    return start != null &&
        end != null &&
        !completedAt.isBefore(start) &&
        completedAt.isBefore(end);
  }

  @override
  void dispose() {
    _completionSubscription?.cancel();
    super.dispose();
  }

  Future<void> _deleteEarning(Map<String, dynamic> ride) async {
    final tripId =
        ride['trip_id']?.toString() ?? ride['id']?.toString() ?? '';
    if (tripId.isEmpty || _deletingTripIds.contains(tripId)) return;
    setState(() => _deletingTripIds.add(tripId));
    final deleted = await ApiService.deleteDriverEarning(tripId: tripId);
    if (deleted) {
      try {
        await deleteDriverTripHistory(tripId);
      } catch (_) {
        // The server deletion still succeeds if local cache cleanup fails.
      }
    }
    if (!mounted) return;
    setState(() {
      _deletingTripIds.remove(tripId);
      if (deleted) {
        _rides.removeWhere(
          (item) =>
              (item['trip_id']?.toString() ?? item['id']?.toString()) ==
              tripId,
        );
        _total = _rides.fold<int>(0, (sum, item) => sum + _earningsFor(item));
      }
    });
    if (!deleted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(tr('Даромадро нест карда натавонистем.'))),
      );
    }
  }

  int _earningsFor(Map<String, dynamic> ride) =>
      int.tryParse(ride['earnings']?.toString() ?? '') ?? 0;

  DateTime? _completedAt(Map<String, dynamic> ride) {
    final value = ride['completed_at']?.toString();
    if (value == null || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  String _formatAmount(int amount) => amount
      .toString()
      .replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ');

  String _formatDate(DateTime date) {
    String twoDigits(int value) => value.toString().padLeft(2, '0');
    return '${twoDigits(date.day)}.${twoDigits(date.month)}.${date.year}  '
        '${twoDigits(date.hour)}:${twoDigits(date.minute)}';
  }

  String get _periodLabel => switch (_period) {
    _EarningsPeriod.day => tr('Рӯз'),
    _EarningsPeriod.week => tr('Ҳафта'),
    _EarningsPeriod.month => tr('Моҳ'),
    _EarningsPeriod.all => tr('Ҳама'),
  };

  void _selectPeriod(_EarningsPeriod period) {
    if (_period == period) return;
    setState(() {
      _period = period;
      _loading = true;
      _rides.clear();
      _total = 0;
    });
    _loadEarnings();
  }

  @override
  Widget build(BuildContext context) {
    final bottomSafeArea = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: Colors.transparent,
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: _sectionTitlePill(Text(
          tr('Даромад'),
          style: TextStyle(
            fontFamily: 'Inter',
            color: dkFg(_ink),
            fontWeight: FontWeight.w700,
          ),
        )),
        backgroundColor: Colors.transparent,
        foregroundColor: dkFg(_ink),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset(dkAsset('assets/background all.png'), fit: BoxFit.cover),
          ),
          const Positioned.fill(child: SnowLayer()),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top + kToolbarHeight,
              ),
              child: RefreshIndicator.noSpinner(
                onRefresh: _loadEarnings,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    20,
                    8,
                    20,
                    114 + bottomSafeArea,
                  ),
                  children: [
                    _buildPeriodFilters(),
                    const SizedBox(height: 18),
                    _buildSummaryCard(),
                    const SizedBox(height: 20),
                    if (!_loading && _error != null)
                      _buildErrorState()
                    else if (!_loading)
                      ..._rides.map(_buildRideCard),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPeriodFilters() {
    const options = <(_EarningsPeriod, String)>[
      (_EarningsPeriod.day, 'Рӯз'),
      (_EarningsPeriod.week, 'Ҳафта'),
      (_EarningsPeriod.month, 'Моҳ'),
      (_EarningsPeriod.all, 'Ҳама'),
    ];
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A172033),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          for (final option in options)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: AnimatedScale(
                  scale: _period == option.$1 ? 1 : 0.96,
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    decoration: BoxDecoration(
                      color: dkBg(_period == option.$1
                          ? _blue
                          : Colors.transparent),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _selectPeriod(option.$1),
                        borderRadius: BorderRadius.circular(14),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: AnimatedDefaultTextStyle(
                              duration: const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              style: TextStyle(
                                color: _period == option.$1
                                    ? dkOn(Colors.white)
                                    : dkFg(_muted),
                                fontWeight: _period == option.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                fontSize: 13,
                              ),
                              child: Text(tr(option.$2)),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSummaryCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: dkEdge(Color(0xFFB8D2FF)), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: dkShadow(Color(0x101769E0)),
            blurRadius: 24,
            offset: Offset(0, 9),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: dkBg(Color(0xFFEAF2FF)),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(
                  AppIcons.payments_rounded,
                  color: dkFg(_blue),
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                _periodLabel,
                style: TextStyle(
                  fontFamily: 'Inter',
                  color: dkFg(_muted),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: _loading
                ? Container(
                    key: const ValueKey('loading'),
                    width: 176,
                    height: 34,
                    decoration: BoxDecoration(
                      color: dkBg(Color(0xFFEAF2FF)),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  )
                : FittedBox(
                    key: ValueKey(_error ?? _total),
                    alignment: Alignment.centerLeft,
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _error != null
                          ? '—'
                          : tr('{v} сомонӣ', {'v': _formatAmount(_total)}),
                      style: TextStyle(
                        fontFamily: 'Inter',
                        color: dkFg(_ink),
                        fontSize: 34,
                        height: 1.1,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.6,
                      ),
                    ),
                  ),
          ),
          const SizedBox(height: 10),
          Text(
            tr('Ҳамагӣ'),
            style: TextStyle(
              fontFamily: 'Inter',
              color: dkFg(_blue),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRideCard(Map<String, dynamic> ride) {
    final from = ride['from_location']?.toString().trim() ?? '';
    final to = ride['to_location']?.toString().trim() ?? '';
    final completedAt = _completedAt(ride);
    final seats = int.tryParse(ride['seats']?.toString() ?? '') ?? 0;
    final amount = _earningsFor(ride);
    final tripId = ride['trip_id']?.toString() ?? ride['id']?.toString() ?? '';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0A172033),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: dkBg(Color(0xFFEAF2FF)),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(AppIcons.route_rounded, color: dkFg(_blue), size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${tr(from)} → ${tr(to)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: dkFg(_ink),
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  tr('{v}  ·  {seats} ҷой', {'v': completedAt == null ? '' : _formatDate(completedAt), 'seats': seats}),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    color: dkFg(_muted),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          IconButton(
            onPressed: _deletingTripIds.contains(tripId)
                ? null
                : () => _deleteEarning(ride),
            tooltip: tr('Нест кардан'),
            visualDensity: VisualDensity.compact,
            constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
            padding: EdgeInsets.zero,
            icon: Icon(
              AppIcons.delete_outline_rounded,
              color: dkFg(_muted),
              size: 19,
            ),
          ),
          Text(
            tr('{v} сомонӣ', {'v': _formatAmount(amount)}),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontFamily: 'Inter',
              color: dkFg(_blue),
              fontSize: 13,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: dkBg(Colors.white),
      borderRadius: BorderRadius.circular(20),
      boxShadow: const [
        BoxShadow(
          color: Color(0x0A172033),
          blurRadius: 16,
          offset: Offset(0, 5),
        ),
      ],
    ),
    child: Column(
      children: [
        Text(
          _error!,
          textAlign: TextAlign.center,
          style: TextStyle(fontFamily: 'Inter', color: dkFg(_muted)),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _loadEarnings,
          icon: const Icon(AppIcons.refresh_rounded, size: 18),
          label: Text(tr('Боз кӯшиш кунед')),
          style: FilledButton.styleFrom(backgroundColor: dkBg(_blue)),
        ),
      ],
    ),
  );
}

Widget _sectionTitlePill(Widget title) => Container(
  constraints: const BoxConstraints(maxWidth: 280),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  decoration: BoxDecoration(
    color: dkBg(LightGlassColors.surface),
    borderRadius: BorderRadius.circular(LightGlassRadius.card),
    border: Border.all(color: dkEdge(LightGlassColors.glassBorderSubtle)),
  ),
  child: DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis, child: title),
);

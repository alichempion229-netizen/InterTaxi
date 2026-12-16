import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intertaxi/app_icons.dart';
import '../constants/light_glass_theme.dart';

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
  StreamSubscription<Map<String, dynamic>>? _completionSubscription;
  Timer? _refreshTimer;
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
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 30),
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
    final response = await ApiService.fetchDriverEarnings(
      period: _period.name,
    );
    if (!mounted || requestVersion != _requestVersion) return;
    final trips = response?['trips'];
    if (response == null || trips is! List) {
      setState(() {
        _loading = false;
        _error = 'Даромадро бор карда натавонистем.';
      });
      return;
    }
    final rows = trips.whereType<Map<String, dynamic>>().toList();
    final rowTotal = rows.fold<int>(0, (sum, ride) =>
        sum + (int.tryParse(ride['earnings']?.toString() ?? '') ?? -1));
    final serverTotal = int.tryParse(response['total']?.toString() ?? '');
    final rowsAreValid = rows.every((ride) {
      final amount = int.tryParse(ride['earnings']?.toString() ?? '');
      final seats = int.tryParse(ride['seats']?.toString() ?? '');
      return amount != null && amount >= 0 && seats != null && seats >= 0;
    });
    if (!rowsAreValid || serverTotal == null || rowTotal != serverTotal) {
      setState(() {
        _loading = false;
        _error = 'Маълумоти даромад нопурра аст.';
      });
      return;
    }
    setState(() {
      _loading = false;
      _rides
        ..clear()
        ..addAll(rows);
      _total = serverTotal;
    });
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _completionSubscription?.cancel();
    super.dispose();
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
    _EarningsPeriod.day => 'Рӯз',
    _EarningsPeriod.week => 'Ҳафта',
    _EarningsPeriod.month => 'Моҳ',
    _EarningsPeriod.all => 'Ҳама',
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
        title: _sectionTitlePill(const Text(
          'Даромад',
          style: TextStyle(
            fontFamily: 'Inter',
            color: _ink,
            fontWeight: FontWeight.w700,
          ),
        )),
        backgroundColor: Colors.transparent,
        foregroundColor: _ink,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadEarnings,
            tooltip: 'Навсозӣ',
            icon: const Icon(AppIcons.refresh_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Positioned.fill(
            child: Image.asset('assets/background all.png', fit: BoxFit.cover),
          ),
          Positioned.fill(
            child: Padding(
              padding: EdgeInsets.only(
                top: MediaQuery.paddingOf(context).top + kToolbarHeight,
              ),
              child: RefreshIndicator(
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
                    if (_loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 38),
                        child: Center(
                          child: CircularProgressIndicator(
                            color: _blue,
                            strokeWidth: 2.5,
                          ),
                        ),
                      )
                    else if (_error != null)
                      _buildErrorState()
                    else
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
        color: Colors.white,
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
                      color: _period == option.$1
                          ? _blue
                          : Colors.transparent,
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
                                    ? Colors.white
                                    : _muted,
                                fontWeight: _period == option.$1
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                                fontSize: 13,
                              ),
                              child: Text(option.$2),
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: const Color(0xFFB8D2FF), width: 1.5),
        boxShadow: const [
          BoxShadow(
            color: Color(0x101769E0),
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
                  color: const Color(0xFFEAF2FF),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  AppIcons.payments_rounded,
                  color: _blue,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Text(
                _periodLabel,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: _muted,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            child: FittedBox(
              key: ValueKey(_loading ? 'loading' : _error ?? _total),
              alignment: Alignment.centerLeft,
              fit: BoxFit.scaleDown,
              child: Text(
                _loading || _error != null
                    ? '—'
                    : '${_formatAmount(_total)} сомонӣ',
                style: const TextStyle(
                  fontFamily: 'Inter',
                  color: _ink,
                  fontSize: 34,
                  height: 1.1,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.6,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Ҳамагӣ',
            style: TextStyle(
              fontFamily: 'Inter',
              color: _blue,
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
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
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
              color: const Color(0xFFEAF2FF),
              borderRadius: BorderRadius.circular(14),
            ),
            child: const Icon(AppIcons.route_rounded, color: _blue, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$from → $to',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    color: _ink,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${completedAt == null ? '' : _formatDate(completedAt)}  ·  $seats ҷой',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    color: _muted,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${_formatAmount(amount)} сомонӣ',
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontFamily: 'Inter',
              color: _blue,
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
      color: Colors.white,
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
          style: const TextStyle(fontFamily: 'Inter', color: _muted),
        ),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: _loadEarnings,
          icon: const Icon(AppIcons.refresh_rounded, size: 18),
          label: const Text('Боз кӯшиш кунед'),
          style: FilledButton.styleFrom(backgroundColor: _blue),
        ),
      ],
    ),
  );
}

Widget _sectionTitlePill(Widget title) => Container(
  constraints: const BoxConstraints(maxWidth: 280),
  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
  decoration: BoxDecoration(
    color: LightGlassColors.surface,
    borderRadius: BorderRadius.circular(LightGlassRadius.card),
    border: Border.all(color: LightGlassColors.glassBorderSubtle),
  ),
  child: DefaultTextStyle.merge(maxLines: 1, overflow: TextOverflow.ellipsis, child: title),
);

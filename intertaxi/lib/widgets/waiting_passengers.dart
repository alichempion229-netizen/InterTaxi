import 'dart:async';

import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Shows a driver the routes where passengers wait for a car. It stays
/// hidden while nobody does.
class WaitingPassengersBanner extends StatefulWidget {
  final Future<List<Map<String, dynamic>>> Function() load;

  /// Opens the announcement form for the picked route.
  final void Function(String from, String to) onPost;

  const WaitingPassengersBanner({
    super.key,
    required this.load,
    required this.onPost,
  });

  @override
  State<WaitingPassengersBanner> createState() =>
      _WaitingPassengersBannerState();
}

class _WaitingPassengersBannerState extends State<WaitingPassengersBanner> {
  List<Map<String, dynamic>> _routes = const [];
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(minutes: 1), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    final routes = await widget.load();
    if (mounted) setState(() => _routes = routes);
  }

  String _title(Map<String, dynamic> route) =>
      '${tr('${route['from_location']}')} → ${tr('${route['to_location']}')}';

  String _waiting(Map<String, dynamic> route) =>
      tr('{count} нафар мошин интизоранд', {'count': route['count']});

  void _openList() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: dkPopup(AppColors.white),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Мусофирон интизоранд'),
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: dkFg(AppColors.textPrimary),
                ),
              ),
              const SizedBox(height: 12),
              for (final route in _routes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: dkBg(AppColors.primaryBlue.withValues(alpha: 0.07)),
                    borderRadius: BorderRadius.circular(18),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      title: Text(
                        _title(route),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: dkFg(AppColors.textPrimary),
                        ),
                      ),
                      subtitle: Text(
                        _waiting(route),
                        style: TextStyle(color: dkFg(AppColors.textSecondary)),
                      ),
                      trailing: Icon(
                        AppIcons.arrow_forward_rounded,
                        color: dkFg(AppColors.primaryBlue),
                      ),
                      onTap: () {
                        Navigator.pop(sheetContext);
                        widget.onPost(
                          '${route['from_location']}',
                          '${route['to_location']}',
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_routes.isEmpty) return const SizedBox.shrink();
    final first = _routes.first;
    final color = dkFg(AppColors.primaryBlue);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Material(
        color: dkBg(AppColors.primaryBlue.withValues(alpha: 0.09)),
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openList,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                Icon(AppIcons.people_outline_rounded, color: color),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _title(first),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: dkFg(AppColors.textPrimary),
                        ),
                      ),
                      Text(
                        _waiting(first),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(AppIcons.chevron_right_rounded, color: color),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

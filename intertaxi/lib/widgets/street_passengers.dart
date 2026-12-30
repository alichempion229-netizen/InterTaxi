import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Lets a driver count the people who got in without booking, so the ride
/// shows the right number of free seats.
class StreetPassengerCounter extends StatefulWidget {
  final int count;
  final int freeSeats;

  /// Sends +1 or -1 to the server.
  final Future<void> Function(int delta) onChange;

  const StreetPassengerCounter({
    super.key,
    required this.count,
    required this.freeSeats,
    required this.onChange,
  });

  @override
  State<StreetPassengerCounter> createState() => _StreetPassengerCounterState();
}

class _StreetPassengerCounterState extends State<StreetPassengerCounter> {
  bool _busy = false;

  /// One change at a time, so a double tap is not counted twice.
  Future<void> _change(int delta) async {
    if (_busy) return;
    setState(() => _busy = true);
    await widget.onChange(delta);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            tr('Мусофирони кӯча: {count}', {'count': widget.count}),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: dkFg(AppColors.textPrimary),
            ),
          ),
        ),
        if (widget.count > 0) ...[
          IconButton(
            key: const ValueKey('street-remove'),
            tooltip: tr('Кам кардан'),
            onPressed: _busy ? null : () => _change(-1),
            icon: Icon(
              Icons.remove_circle_outline_rounded,
              color: dkFg(AppColors.primaryBlue),
            ),
          ),
          const SizedBox(width: 4),
        ],
        OutlinedButton.icon(
          key: const ValueKey('street-add'),
          onPressed: _busy || widget.freeSeats < 1 ? null : () => _change(1),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          icon: const Icon(AppIcons.person_pin_circle_rounded, size: 18),
          label: Text(tr('+1 мусофир')),
        ),
      ],
    );
  }
}

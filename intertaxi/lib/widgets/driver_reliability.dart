import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// How many trips a driver finished and how often they cancelled on accepted
/// passengers. Shows nothing for a driver with neither.
class DriverReliability extends StatelessWidget {
  final Map<String, dynamic> trip;

  /// Colour of the text, so it fits the card it sits on.
  final Color color;

  const DriverReliability({super.key, required this.trip, required this.color});

  @override
  Widget build(BuildContext context) {
    final completed = int.tryParse('${trip['driver_completed_trips']}') ?? 0;
    final cancelled = int.tryParse('${trip['driver_cancelled_trips']}') ?? 0;
    if (completed == 0 && cancelled == 0) return const SizedBox.shrink();
    return Text(
      '${tr('{count} сафар анҷом шуд', {'count': completed})} · '
      '${tr('{count} бор бекор кард', {'count': cancelled})}',
      style: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: color,
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// Asks for the new day and time, starting from the announced one. Null when
/// the driver backs out.
Future<DateTime?> pickNewDeparture(BuildContext context, String current) async {
  final now = DateTime.now();
  final announced = DateTime.tryParse(current)?.toLocal();
  final start = announced != null && announced.isAfter(now) ? announced : now;
  final last = now.add(const Duration(days: 30));
  final date = await showDatePicker(
    context: context,
    initialDate: start.isAfter(last) ? last : start,
    firstDate: now,
    lastDate: last,
  );
  if (date == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(start),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}

class ChangeDepartureButton extends StatelessWidget {
  final VoidCallback onPressed;

  const ChangeDepartureButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: onPressed,
    style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
    icon: const Icon(Icons.schedule_rounded, size: 18),
    label: Text(tr('Тағйири вақти рафтан')),
  );
}

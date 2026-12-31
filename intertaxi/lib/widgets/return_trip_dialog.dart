import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

/// Offers the driver to announce the way back after a finished trip.
/// Returns true only when the driver chooses to publish it.
Future<bool> showReturnTripDialog(
  BuildContext context, {
  required String from,
  required String to,
}) async {
  final publish = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(tr('Сафар ба охир расид')),
      content: Text('${tr(from)} → ${tr(to)}'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(tr('Ҳоло не')),
        ),
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(tr('Эълони бозгашт')),
        ),
      ],
    ),
  );
  return publish ?? false;
}

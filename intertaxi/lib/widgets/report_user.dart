import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// The reasons the server accepts, by code.
const reportReasons = {
  'rude': 'Муомилаи дағал',
  'danger': 'Рондани хатарнок',
  'fraud': 'Фиреб ё нархи дигар',
  'other': 'Сабаби дигар',
};

/// Reports the other side of a ride, and blocks them when asked.
class ReportUserButton extends StatefulWidget {
  /// One of the two names whom the report is about.
  final String bookingId;
  final String tripId;

  /// An icon for an app bar instead of a labelled button.
  final bool compact;

  final Future<Map<String, dynamic>> Function(Map<String, Object> body) send;
  final Future<bool> Function(String blockId) unblock;

  const ReportUserButton({
    super.key,
    this.bookingId = '',
    this.tripId = '',
    this.compact = false,
    this.send = ApiService.reportUser,
    this.unblock = ApiService.unblockUser,
  });

  @override
  State<ReportUserButton> createState() => _ReportUserButtonState();
}

class _ReportUserButtonState extends State<ReportUserButton> {
  bool _busy = false;

  Future<void> _ask() async {
    final report = await showModalBottomSheet<Map<String, Object>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: dkPopup(AppColors.white),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => const _ReportSheet(),
    );
    if (report == null || !mounted) return;
    setState(() => _busy = true);
    // Kept, because the card may be gone by the time the server answers.
    final messenger = ScaffoldMessenger.of(context);
    final unblock = widget.unblock;
    final result = await widget.send({
      if (widget.bookingId.isNotEmpty) 'booking_id': widget.bookingId,
      if (widget.tripId.isNotEmpty) 'trip_id': widget.tripId,
      ...report,
    });
    if (mounted) setState(() => _busy = false);
    final done = result['ok'] == true;
    final blockId = '${result['block_id'] ?? ''}';
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          !done
              ? '${result['error'] ?? tr('Хатогӣ рӯй дод')}'
              : blockId.isEmpty
              ? tr('Шикоят қабул шуд')
              : tr('Шикоят қабул шуд. Корбар блок шуд.'),
        ),
        duration: const Duration(seconds: 8),
        persist: false,
        action: done && blockId.isNotEmpty
            ? SnackBarAction(
                label: tr('Кушодани блок'),
                onPressed: () => unblock(blockId),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = dkFg(AppColors.textSecondary);
    if (widget.compact) {
      return IconButton(
        tooltip: tr('Шикоят'),
        onPressed: _busy ? null : _ask,
        icon: Icon(Icons.flag_outlined, color: color),
      );
    }
    return TextButton.icon(
      onPressed: _busy ? null : _ask,
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        foregroundColor: color,
      ),
      icon: const Icon(Icons.flag_outlined, size: 18),
      label: Text(tr('Шикоят')),
    );
  }
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet();

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();
  String? _reason;
  bool _block = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = TextStyle(color: dkFg(AppColors.textPrimary));
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          16,
          20,
          16,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Аз чӣ шикоят мекунед?'),
              style: text.copyWith(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (value) => setState(() => _reason = value),
              child: Column(
                children: [
                  for (final entry in reportReasons.entries)
                    RadioListTile<String>(
                      value: entry.key,
                      title: Text(tr(entry.value), style: text),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _note,
              maxLength: 300,
              maxLines: 2,
              style: text,
              decoration: InputDecoration(
                labelText: tr('Тафсилот (ихтиёрӣ)'),
                border: const OutlineInputBorder(),
              ),
            ),
            CheckboxListTile(
              value: _block,
              onChanged: (value) => setState(() => _block = value ?? false),
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(tr('Блок кардани ин корбар'), style: text),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _reason == null
                  ? null
                  : () => Navigator.pop<Map<String, Object>>(context, {
                      'reason': _reason!,
                      'note': _note.text.trim(),
                      'block': _block,
                    }),
              child: Text(tr('Фиристодани шикоят')),
            ),
          ],
        ),
      ),
    );
  }
}

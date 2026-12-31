import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// The server's note on a request the driver did not answer in time.
const expiredBookingText =
    'Ронанда дар 15 дақиқа ҷавоб надод. Мошини дигарро интихоб кунед.';

bool isExpiredBooking(Map<String, dynamic> booking) =>
    booking['status'] == 'rejected' &&
    booking['decision_message'] == expiredBookingText;

/// The reasons the server accepts, by code.
const cancelReasons = {
  'plans': 'Нақшаам тағйир ёфт',
  'other_car': 'Мошини дигар ёфтам',
  'driver': 'Бо ронанда мувофиқ нашудем',
  'other': 'Сабаби дигар',
};

String cancelReasonName(Object? code) {
  final name = cancelReasons['$code'];
  return name == null ? '' : tr(name);
}

/// Cancels a booking after the passenger picks why.
class CancelBookingButton extends StatefulWidget {
  final Future<void> Function(String reason) onCancel;

  const CancelBookingButton({super.key, required this.onCancel});

  @override
  State<CancelBookingButton> createState() => _CancelBookingButtonState();
}

class _CancelBookingButtonState extends State<CancelBookingButton> {
  bool _busy = false;

  Future<void> _ask() async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: dkPopup(AppColors.white),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(8, 20, 8, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  tr('Чаро бекор мекунед?'),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: dkFg(AppColors.textPrimary),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              for (final entry in cancelReasons.entries)
                ListTile(
                  title: Text(
                    tr(entry.value),
                    style: TextStyle(color: dkFg(AppColors.textPrimary)),
                  ),
                  onTap: () => Navigator.pop(sheetContext, entry.key),
                ),
            ],
          ),
        ),
      ),
    );
    if (reason == null || !mounted) return;
    setState(() => _busy = true);
    await widget.onCancel(reason);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: _busy ? null : _ask,
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: dkFg(Colors.redAccent),
    ),
    child: Text(tr('Бекор кардани брон')),
  );
}

/// Warns a driver that this passenger did not come before.
class NoShowWarning extends StatelessWidget {
  final Object? count;

  const NoShowWarning({super.key, required this.count});

  @override
  Widget build(BuildContext context) {
    final times = count is int ? count as int : 0;
    if (times <= 0) return const SizedBox.shrink();
    return Text(
      tr('⚠️ Ин мусофир {count} бор наомадааст', {'count': times}),
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: dkFg(const Color(0xFFD97706)),
      ),
    );
  }
}

/// Lets the driver mark, or unmark, that a passenger did not come.
class NoShowButton extends StatefulWidget {
  final bool marked;

  /// Sends the new value. Returns whether the server took it.
  final Future<bool> Function(bool value) onChange;

  const NoShowButton({
    super.key,
    required this.marked,
    required this.onChange,
  });

  @override
  State<NoShowButton> createState() => _NoShowButtonState();
}

class _NoShowButtonState extends State<NoShowButton> {
  late bool _marked = widget.marked;
  bool _busy = false;

  Future<void> _toggle() async {
    final value = !_marked;
    // Marking follows the passenger to later drivers, so it is confirmed.
    if (value) {
      final sure = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(tr('Мусофир наомад?')),
          content: Text(tr('Ронандаҳои дигар инро мебинанд.')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr('Не')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(tr('Ҳа')),
            ),
          ],
        ),
      );
      if (sure != true || !mounted) return;
    }
    setState(() => _busy = true);
    final saved = await widget.onChange(value);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (saved) _marked = value;
    });
  }

  @override
  Widget build(BuildContext context) => OutlinedButton(
    onPressed: _busy ? null : _toggle,
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(48, 48),
      foregroundColor: dkFg(const Color(0xFFD97706)),
    ),
    child: Text(_marked ? tr('Қайди «Наомад»-ро бекор кардан') : tr('Наомад')),
  );
}

import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

typedef LostItemReport =
    Future<Map<String, dynamic>> Function(String bookingId, String description);
typedef LostItemReply =
    Future<Map<String, dynamic>> Function(String bookingId, bool found);

void _showError(ScaffoldMessengerState messenger, Object? error) =>
    messenger.showSnackBar(
      SnackBar(content: Text('${error ?? tr('Хатогӣ рӯй дод')}')),
    );

/// The passenger's side: tell the driver about something left in the car, then
/// follow the answer.
class LostItemPassenger extends StatefulWidget {
  final Map<String, dynamic> booking;
  final LostItemReport report;

  const LostItemPassenger({
    super.key,
    required this.booking,
    this.report = ApiService.reportLostItem,
  });

  @override
  State<LostItemPassenger> createState() => _LostItemPassengerState();
}

class _LostItemPassengerState extends State<LostItemPassenger> {
  Future<void> _ask() async {
    final messenger = ScaffoldMessenger.of(context);
    var text = '';
    final description = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Чизам дар мошин монд')),
        content: TextField(
          autofocus: true,
          maxLength: 200,
          maxLines: 2,
          onChanged: (value) => text = value,
          decoration: InputDecoration(
            labelText: tr('Чӣ мондааст?'),
            border: const OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('Баъдтар')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, text.trim()),
            child: Text(tr('Фиристодан')),
          ),
        ],
      ),
    );
    if (description == null || description.isEmpty || !mounted) return;
    final result = await widget.report(
      widget.booking['id']?.toString() ?? '',
      description,
    );
    if (result['ok'] != true) return _showError(messenger, result['error']);
    widget.booking['lost_item'] = description;
    widget.booking['lost_item_status'] = 'open';
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.booking['lost_item_status']?.toString() ?? '';
    if (status.isEmpty) {
      return TextButton.icon(
        onPressed: _ask,
        style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
        icon: const Icon(Icons.work_outline_rounded, size: 18),
        label: Text(tr('Чизам дар мошин монд')),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        '${tr('Чизи мондагӣ')}: ${widget.booking['lost_item']}\n'
        '${switch (status) {
          'found' => tr('Ронанда онро ёфт. Бо ӯ тамос гиред.'),
          'not_found' => tr('Ронанда онро дар мошин наёфт.'),
          _ => tr('Ҷавоби ронанда ҳоло интизор аст.'),
        }}',
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: dkFg(const Color(0xFFD97706)),
        ),
      ),
    );
  }
}

/// The driver's side: what was left, and whether it is in the car.
class LostItemDriver extends StatefulWidget {
  final Map<String, dynamic> booking;
  final LostItemReply reply;

  const LostItemDriver({
    super.key,
    required this.booking,
    this.reply = ApiService.replyLostItem,
  });

  @override
  State<LostItemDriver> createState() => _LostItemDriverState();
}

class _LostItemDriverState extends State<LostItemDriver> {
  bool _sending = false;

  Future<void> _answer(bool found) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _sending = true);
    final result = await widget.reply(
      widget.booking['id']?.toString() ?? '',
      found,
    );
    if (result['ok'] == true) {
      widget.booking['lost_item_status'] = found ? 'found' : 'not_found';
    } else {
      _showError(messenger, result['error']);
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.booking['lost_item_status']?.toString() ?? '';
    if (status.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 12),
        Text(
          '${tr('Чизи мондагӣ')}: ${widget.booking['lost_item']}',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: dkFg(const Color(0xFFD97706)),
          ),
        ),
        const SizedBox(height: 8),
        // The answer can be changed: a thing may turn up later.
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: Text(tr('Ёфтам')),
              selected: status == 'found',
              onSelected: _sending ? null : (_) => _answer(true),
            ),
            ChoiceChip(
              label: Text(tr('Дар мошин нест')),
              selected: status == 'not_found',
              onSelected: _sending ? null : (_) => _answer(false),
            ),
          ],
        ),
      ],
    );
  }
}

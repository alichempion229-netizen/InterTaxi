import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_icons.dart';
import '../l10n/app_localizations.dart';
import '../services/phone_dialer.dart';
import '../services/text_sharer.dart';
import '../theme/app_theme.dart';

/// What a passenger's family reads about the ride. Unknown lines are left out.
String tripMessage(Map<String, dynamic> booking) {
  String read(String key) => booking[key]?.toString().trim() ?? '';
  String two(int value) => value.toString().padLeft(2, '0');

  final time = DateTime.tryParse(read('departure_time'));
  final driver = [
    read('driver_name'),
    PhoneDialer.normalize(read('driver_phone')),
  ].where((part) => part.isNotEmpty).join(', ');
  final car = [
    '${read('car_brand')} ${read('car_model')}'.trim(),
    read('car_color'),
    read('car_plate'),
  ].where((part) => part.isNotEmpty).join(', ');

  return [
    tr('Ман бо InterTaxi меравам.'),
    '${tr('Масир')}: ${tr(read('from_location'))} → ${tr(read('to_location'))}',
    if (time != null)
      '${tr('Вақт')}: ${two(time.day)}.${two(time.month)} '
          '${two(time.hour)}:${two(time.minute)}',
    if (driver.isNotEmpty) '${tr('Ронанда')}: $driver',
    if (car.isNotEmpty) '${tr('Мошин')}: $car',
  ].join('\n');
}

/// Sends the ride's details wherever the passenger chooses.
class ShareTripButton extends StatelessWidget {
  final Map<String, dynamic> booking;

  const ShareTripButton({super.key, required this.booking});

  Future<void> _share(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final text = tripMessage(booking);
    if (await TextSharer.share(text)) return;
    await Clipboard.setData(ClipboardData(text: text));
    messenger.showSnackBar(
      SnackBar(content: Text(tr('Матн нусхабардорӣ шуд'))),
    );
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => _share(context),
    style: TextButton.styleFrom(
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 14),
      backgroundColor: dkBg(const Color(0xFF1769E0).withValues(alpha: 0.10)),
      foregroundColor: dkFg(const Color(0xFF1769E0)),
      shape: const StadiumBorder(),
    ),
    icon: const Icon(AppIcons.send_rounded, size: 18),
    label: Text(tr('Фиристодан ба оила')),
  );
}

import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../services/phone_dialer.dart';
import '../theme/app_theme.dart';

bool isParcel(Map<String, dynamic> booking) => booking['kind'] == 'parcel';

/// What is being sent and who receives it, for the sender and the driver.
class ParcelInfo extends StatelessWidget {
  final Map<String, dynamic> booking;

  /// The driver can call the receiver.
  final bool canCall;

  const ParcelInfo({super.key, required this.booking, this.canCall = false});

  @override
  Widget build(BuildContext context) {
    final phone = '${booking['receiver_phone'] ?? ''}';
    final style = TextStyle(
      fontSize: 13,
      height: 1.35,
      fontWeight: FontWeight.w600,
      color: dkFg(AppColors.textPrimary),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('Посылка: {description}', {
            'description': booking['parcel_description'] ?? '',
          }),
          style: style,
        ),
        Text(
          tr('Қабулкунанда: {name}, {phone}', {
            'name': booking['receiver_name'] ?? '',
            'phone': phone,
          }),
          style: style,
        ),
        if (canCall && phone.isNotEmpty)
          TextButton.icon(
            onPressed: () => PhoneDialer.open(phone),
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            icon: const Icon(AppIcons.phone_rounded, size: 18),
            label: Text(tr('Занг ба қабулкунанда')),
          ),
      ],
    );
  }
}

import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Marks a ride the driver offers to women and families.
class WomenFamiliesBadge extends StatelessWidget {
  const WomenFamiliesBadge({super.key});

  @override
  Widget build(BuildContext context) {
    final color = dkFg(AppColors.primaryBlue);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: dkBg(AppColors.primaryBlue.withValues(alpha: 0.10)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.people_outline_rounded, size: 14, color: color),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              tr('Барои занон ва оилаҳо'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Where the passenger gets into the car. [value] is sent to the backend.
enum PickupChoice {
  station('station'),
  home('home');

  const PickupChoice(this.value);

  final String value;
}

/// What the driver reads about the passenger's choice, or null for bookings
/// made without one.
String? pickupTextForDriver(Object? value) => switch (value) {
  'station' => tr('Ба вокзал меояд'),
  'home' => tr('Аз хона гирифтан лозим'),
  _ => null,
};

/// Asks the passenger where to be picked up. Returns null when closed.
Future<PickupChoice?> showPickupChoiceDialog(BuildContext context) =>
    showDialog<PickupChoice>(
      context: context,
      builder: (context) => const _PickupChoiceDialog(),
    );

class _PickupChoiceDialog extends StatelessWidget {
  const _PickupChoiceDialog();

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: dkPopup(AppColors.white),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
        side: ThemeSetting.dark.value
            ? const BorderSide(color: DarkColors.line)
            : BorderSide.none,
      ),
      insetPadding: const EdgeInsets.all(24),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Аз куҷо савор мешавед?'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: dkFg(AppColors.textPrimary),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              tr('Худатон ба вокзал меоед ё ронанда аз хона гирад?'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 14,
                height: 1.35,
                color: dkFg(AppColors.textSecondary),
              ),
            ),
            const SizedBox(height: 18),
            _ChoiceTile(
              icon: AppIcons.location_on_rounded,
              title: tr('Худам ба вокзал меоям'),
              onTap: () => Navigator.pop(context, PickupChoice.station),
            ),
            const SizedBox(height: 10),
            _ChoiceTile(
              icon: AppIcons.home_rounded,
              title: tr('Аз хона маро гиред'),
              subtitle: tr('Рақами ронанда баъди тасдиқ намоён мешавад'),
              onTap: () => Navigator.pop(context, PickupChoice.home),
            ),
            const SizedBox(height: 6),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(tr('Бекор кардан')),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChoiceTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const _ChoiceTile({
    required this.icon,
    required this.title,
    this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final subtitle = this.subtitle;
    return Material(
      color: dkBg(AppColors.primaryBlue.withValues(alpha: 0.07)),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: dkLine(AppColors.primaryBlue.withValues(alpha: 0.18)),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: dkBg(AppColors.primaryBlue),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, size: 21, color: dkOn(AppColors.white)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: dkFg(AppColors.textPrimary),
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 13,
                          color: dkFg(AppColors.textSecondary),
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                AppIcons.chevron_right_rounded,
                size: 20,
                color: dkFg(AppColors.primaryBlue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

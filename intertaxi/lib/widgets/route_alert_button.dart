import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Asks to be told when a car appears on the searched route.
class RouteAlertButton extends StatefulWidget {
  /// Returns null on success, otherwise the text of the problem.
  final Future<String?> Function() onSubscribe;

  const RouteAlertButton({super.key, required this.onSubscribe});

  @override
  State<RouteAlertButton> createState() => _RouteAlertButtonState();
}

class _RouteAlertButtonState extends State<RouteAlertButton> {
  bool _sending = false;
  bool _waiting = false;

  Future<void> _subscribe() async {
    setState(() => _sending = true);
    final error = await widget.onSubscribe();
    if (!mounted) return;
    setState(() {
      _sending = false;
      _waiting = error == null;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error ?? tr('Вақте мошин пайдо шавад, ба шумо хабар медиҳем'),
        ),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final color = dkFg(AppColors.primaryBlue);
    final background = dkBg(AppColors.primaryBlue.withValues(alpha: 0.10));
    return FilledButton.icon(
      onPressed: _sending || _waiting ? null : _subscribe,
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 22),
        backgroundColor: background,
        foregroundColor: color,
        disabledBackgroundColor: background,
        disabledForegroundColor: color,
        shape: const StadiumBorder(),
        textStyle: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      icon: _sending
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : Icon(
              _waiting
                  ? AppIcons.check_rounded
                  : AppIcons.notifications_active_rounded,
              size: 18,
            ),
      label: Text(_waiting ? tr('Хабар медиҳем') : tr('Хабарам диҳед')),
    );
  }
}

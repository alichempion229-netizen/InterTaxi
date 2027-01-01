import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The silver plate behind a car brand's logo in the dark theme. Most logos
/// are black or dark blue, so they would vanish on the dark cards. The light
/// theme shows the logo alone, as before.
class LogoPlate extends StatelessWidget {
  const LogoPlate({super.key, required this.child, this.size});

  final Widget child;

  /// The plate fills its parent when this is null.
  final double? size;

  /// Turns the white box of a logo picture into the plate's own colour.
  static Color? get pictureColor =>
      ThemeSetting.dark.value ? DarkColors.accent : null;

  @override
  Widget build(BuildContext context) {
    if (!ThemeSetting.dark.value) return child;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: DarkColors.accent,
        borderRadius: BorderRadius.circular(10),
      ),
      // A soft light from above, like polished metal.
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(10),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.white.withValues(alpha: 0.28),
            Colors.white.withValues(alpha: 0),
          ],
          stops: const [0, 0.6],
        ),
      ),
      child: child,
    );
  }
}

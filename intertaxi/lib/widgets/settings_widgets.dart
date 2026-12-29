import 'package:flutter/material.dart';
import 'package:intertaxi/theme/app_theme.dart';

import '../constants/app_colors.dart';

/// A rounded card that groups settings rows. It is a [Material], so the rows
/// keep their tap ripple.
class SettingsCard extends StatelessWidget {
  const SettingsCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: dkCard(AppColors.white),
      elevation: 6,
      shadowColor: dkShadow(const Color(0x333B82F6)),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(
          color: dkLine(AppColors.primaryBlue.withValues(alpha: 0.14)),
        ),
      ),
      child: Column(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0)
              Divider(
                height: 1,
                indent: 56,
                endIndent: 16,
                color: dkLine(AppColors.cardBorder),
              ),
            children[i],
          ],
        ],
      ),
    );
  }
}

/// The small heading above a group of settings.
class SettingsLabel extends StatelessWidget {
  const SettingsLabel(this.text, {super.key, this.neon = false});

  final String text;

  /// Pale, glowing letters in the dark theme.
  final bool neon;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: neon && ThemeSetting.dark.value
              ? DarkColors.accent
              : dkFg(AppColors.textSecondary),
          shadows: neon ? dkNeonText : null,
        ),
      ),
    );
  }
}

/// Fades and lifts [child] into place once. A larger [order] starts later.
class SettingsEntrance extends StatelessWidget {
  const SettingsEntrance({super.key, required this.order, required this.child});

  final int order;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: 420 + order * 90),
      curve: Interval(order * 0.12, 1, curve: Curves.easeOutCubic),
      builder: (context, progress, child) => Opacity(
        opacity: progress,
        child: Transform.translate(
          offset: Offset(0, (1 - progress) * 18),
          child: child,
        ),
      ),
      child: child,
    );
  }
}

/// The pale glow behind neon letters, in the dark theme only.
List<Shadow>? get dkNeonText => ThemeSetting.dark.value
    ? [
        Shadow(
          color: DarkColors.accent.withValues(alpha: 0.85),
          blurRadius: 10,
        ),
      ]
    : null;

/// A pale neon outline and glow around a settings block, in the dark theme
/// only. [radius] is the corner radius of [child].
class NeonFrame extends StatelessWidget {
  const NeonFrame({super.key, required this.radius, required this.child});

  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ThemeSetting.dark,
      // The tree keeps the same shape in both themes, so switching the theme
      // does not restart the child's animations.
      builder: (context, dark, child) {
        final corners = BorderRadius.circular(radius);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: corners,
            boxShadow: [
              if (dark)
                BoxShadow(
                  color: DarkColors.accent.withValues(alpha: 0.45),
                  blurRadius: 14,
                  blurStyle: BlurStyle.outer,
                ),
            ],
          ),
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: corners,
              border: dark
                  ? Border.all(color: DarkColors.accent, width: 1.2)
                  : null,
            ),
            child: child,
          ),
        );
      },
      child: child,
    );
  }
}

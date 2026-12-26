import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

class SomoniLetter extends StatelessWidget {
  final double size;
  final Color color;

  const SomoniLetter({super.key, this.size = 20, required this.color});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Center(
        child: Text(
          tr('с.'),
          style: TextStyle(
            fontSize: size,
            fontWeight: FontWeight.w800,
            color: dkFg(color),
            height: 1,
          ),
        ),
      ),
    );
  }
}

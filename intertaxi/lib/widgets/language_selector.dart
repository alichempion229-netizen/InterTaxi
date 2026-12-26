import 'package:intertaxi/theme/app_theme.dart';
import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';

/// Radio list for choosing the app language, used by both settings screens.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key});

  // Each language is named in itself, so these are not translated.
  static const Map<String, String> _names = {
    'tg': 'Тоҷикӣ',
    'ru': 'Русский',
    'en': 'English',
  };

  @override
  Widget build(BuildContext context) {
    return RadioGroup<String>(
      groupValue: AppLocalizations.language.value,
      onChanged: (value) => AppLocalizations.setLanguage(value!),
      child: Column(
        children: [
          for (final entry in _names.entries)
            RadioListTile<String>(
              value: entry.key,
              title: Text(
                entry.value,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: dkFg(AppColors.textPrimary),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

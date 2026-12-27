import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'swim_tabs.dart';

/// Tab panel for choosing the app language, used by the settings and setup
/// screens.
class LanguageSelector extends StatelessWidget {
  const LanguageSelector({super.key});

  // Each language is named in itself, so these are not translated.
  static const List<({String code, String short, String name})> _languages = [
    (code: 'tg', short: 'TJ', name: 'Тоҷикӣ'),
    (code: 'ru', short: 'RU', name: 'Русский'),
    (code: 'en', short: 'EN', name: 'English'),
  ];

  static const TextStyle _shortStyle = TextStyle(
    fontSize: 17,
    fontWeight: FontWeight.w800,
    letterSpacing: 1,
  );

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String>(
      valueListenable: AppLocalizations.language,
      builder: (context, code, _) => SwimTabs(
        tabs: [
          for (final language in _languages)
            (
              top: Text(language.short, style: _shortStyle),
              name: language.name,
            ),
        ],
        selected: _languages.indexWhere((language) => language.code == code),
        onSelected: (i) => AppLocalizations.setLanguage(_languages[i].code),
      ),
    );
  }
}

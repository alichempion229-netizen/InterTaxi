import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'translations_en.dart';
import 'translations_ru.dart';

/// Returns [text] (the Tajik source string) in the selected app language.
/// `{name}` placeholders are filled from [args].
String tr(String text, [Map<String, Object?> args = const {}]) =>
    AppLocalizations.translate(text, args);

/// Like [tr], for bottom navigation labels, which are shorter in Russian.
String trNav(String text) =>
    (AppLocalizations.language.value == 'ru' ? _russianNavLabels[text] : null) ??
    tr(text);

const Map<String, String> _russianNavLabels = {
  'Асосӣ': 'Главная',
  'Эълонҳо': 'Лента',
  'Масир': 'Рейсы',
  'Паёмҳо': 'Чаты',
  'Профил': 'Профиль',
};

/// Localization adapter: the Tajik source string is the lookup key.
class AppLocalizations {
  const AppLocalizations(this.locale);

  final Locale locale;

  static AppLocalizations of(BuildContext context) =>
      Localizations.of<AppLocalizations>(context, AppLocalizations)!;

  static const String _windows1251High =
      '\u0402\u0403\u201A\u0453\u201E\u2026\u2020\u2021'
      '\u20AC\u2030\u0409\u2039\u040A\u040C\u040B\u040F'
      '\u0452\u2018\u2019\u201C\u201D\u2022\u2013\u2014'
      '\uFFFD\u2122\u0459\u203A\u045A\u045C\u045B\u045F'
      '\u00A0\u040E\u045E\u0408\u00A4\u0490\u00A6\u00A7'
      '\u0401\u00A9\u0404\u00AB\u00AC\u00AD\u00AE\u0407'
      '\u00B0\u00B1\u0406\u0456\u0491\u00B5\u00B6\u00B7'
      '\u0451\u2116\u0454\u00BB\u0458\u0405\u0455\u0457'
      '\u0410\u0411\u0412\u0413\u0414\u0415\u0416\u0417'
      '\u0418\u0419\u041A\u041B\u041C\u041D\u041E\u041F'
      '\u0420\u0421\u0422\u0423\u0424\u0425\u0426\u0427'
      '\u0428\u0429\u042A\u042B\u042C\u042D\u042E\u042F'
      '\u0430\u0431\u0432\u0433\u0434\u0435\u0436\u0437'
      '\u0438\u0439\u043A\u043B\u043C\u043D\u043E\u043F'
      '\u0440\u0441\u0442\u0443\u0444\u0445\u0446\u0447'
      '\u0448\u0449\u044A\u044B\u044C\u044D\u044E\u044F';

  static const String languageKey = 'app_language';
  static const Set<String> languageCodes = {'tg', 'ru', 'en'};

  /// The selected app language. Tajik is the default.
  static final ValueNotifier<String> language = ValueNotifier('tg');

  /// Restores the saved language. Call before the first frame.
  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(languageKey);
    if (languageCodes.contains(saved)) language.value = saved!;
  }

  static Future<void> setLanguage(String code) async {
    if (!languageCodes.contains(code)) return;
    language.value = code;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(languageKey, code);
  }

  /// Clears stored data but keeps the language, snow, theme and setup choices.
  static Future<void> clearPreferences(SharedPreferences prefs) async {
    final saved = prefs.getString(languageKey);
    final snow = prefs.getBool('snow_enabled');
    final dark = prefs.getBool('dark_theme');
    final setup = prefs.getBool('setup_done');
    await prefs.clear();
    if (setup != null) await prefs.setBool('setup_done', setup);
    if (saved != null) await prefs.setString(languageKey, saved);
    if (snow != null) await prefs.setBool('snow_enabled', snow);
    if (dark != null) await prefs.setBool('dark_theme', dark);
  }

  static String translate(
    String text, [
    Map<String, Object?> args = const {},
  ]) {
    final source = _repairMojibake(text);
    var result = switch (language.value) {
          'ru' => russianTranslations[source],
          'en' => englishTranslations[source],
          _ => null,
        } ??
        source;
    if (args.isNotEmpty) {
      result = result.replaceAllMapped(
        RegExp(r'\{(\w+)\}'),
        (match) => args.containsKey(match[1]) ? '${args[match[1]]}' : match[0]!,
      );
    }
    return result;
  }

  static String _repairMojibake(String text) {
    final suspiciousPairs = RegExp(
      r'[\u0420\u0421\u0422][\u0400-\u04FF]',
    ).allMatches(text).length;
    if (suspiciousPairs < 2) return text;

    final bytes = <int>[];
    for (final rune in text.runes) {
      if (rune < 0x80) {
        bytes.add(rune);
        continue;
      }
      final index = _windows1251High.indexOf(String.fromCharCode(rune));
      if (index < 0 || index == 24) return text;
      bytes.add(index + 0x80);
    }

    try {
      return utf8.decode(bytes);
    } on FormatException {
      return text;
    }
  }

  String text(String value) => translate(value);

}

class AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'tg';

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(AppLocalizationsDelegate old) => false;
}

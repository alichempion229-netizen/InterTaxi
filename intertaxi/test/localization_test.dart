import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/l10n/translations_en.dart';
import 'package:intertaxi/l10n/translations_ru.dart';
import 'package:intertaxi/main.dart';
import 'package:intertaxi/screens/driver_earnings_screen.dart';
import 'package:intertaxi/screens/role_selection_screen.dart';
import 'package:intertaxi/widgets/app_bottom_nav.dart';
import 'package:intertaxi/widgets/city_selection_modal.dart';
import 'package:shared_preferences/shared_preferences.dart';

Set<String> _placeholders(String text) =>
    RegExp(r'\{\w+\}').allMatches(text).map((m) => m[0]!).toSet();

void main() {
  tearDown(() => AppLocalizations.language.value = 'tg');

  test('Russian and English have the same keys and placeholders', () {
    expect(englishTranslations.keys.toSet(), russianTranslations.keys.toSet());
    for (final map in [russianTranslations, englishTranslations]) {
      for (final entry in map.entries) {
        expect(
          _placeholders(entry.value),
          _placeholders(entry.key),
          reason: entry.key,
        );
      }
    }
  });

  test('every literal passed to tr() has a translation', () {
    final call = RegExp(r"\btr\(\s*'((?:\\.|[^'\\$])*)'");
    final missing = <String>{};
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      for (final match in call.allMatches(file.readAsStringSync())) {
        final key = match[1]!.replaceAll(r'\n', '\n');
        // Escaped literals and the map attribution are left as written.
        if (key.contains(r'\u') || key.contains('OpenStreetMap')) continue;
        if (!russianTranslations.containsKey(key)) missing.add(key);
      }
    }
    expect(missing, isEmpty);
  });

  test('Tajik is the default and the choice is saved', () async {
    SharedPreferences.setMockInitialValues({});
    await AppLocalizations.load();
    expect(tr('Танзимот'), 'Танзимот');

    await AppLocalizations.setLanguage('ru');
    expect(tr('Танзимот'), 'Настройки');
    expect(tr('{seats} ҷой', {'seats': 3}), 'Мест: 3');

    final prefs = await SharedPreferences.getInstance();
    await AppLocalizations.clearPreferences(prefs);
    AppLocalizations.language.value = 'tg';
    await AppLocalizations.load();
    expect(AppLocalizations.language.value, 'ru');
  });

  testWidgets('Russian nav labels fit one line on a small screen', (
    tester,
  ) async {
    final font = FontLoader('Inter');
    for (final weight in ['SemiBold', 'Bold']) {
      final bytes = File('assets/fonts/Inter_18pt-$weight.ttf');
      font.addFont(
        Future.value(ByteData.sublistView(bytes.readAsBytesSync())),
      );
    }
    await font.load();
    AppLocalizations.language.value = 'ru';
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const driver = ['Асосӣ', 'Масир', 'Паёмҳо', 'Профил'];
    const passenger = ['Асосӣ', 'Эълонҳо', 'Масир', 'Паёмҳо', 'Профил'];
    for (final keys in [driver, passenger]) {
      for (var selected = 0; selected < keys.length; selected++) {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(fontFamily: 'Inter'),
            home: Scaffold(
              bottomNavigationBar: AppBottomNav(
                currentIndex: selected,
                onTap: (_) {},
                items: [
                  for (final key in keys)
                    AppNavItem(icon: Icons.circle, label: trNav(key)),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        for (final key in keys) {
          final label = find.text(trNav(key));
          final slot = find.ancestor(
            of: label,
            matching: find.byType(FittedBox),
          );
          // Not wider than its slot, so it is never shrunk.
          expect(
            tester.getSize(label).width,
            lessThanOrEqualTo(tester.getSize(slot).width),
            reason: trNav(key),
          );
        }
      }
    }
  });

  final screens = <String, Widget Function()>{
    'role selection': () => const RoleSelectionScreen(
      passengerName: 'Test',
      passengerPhone: '+992900000000',
    ),
    'driver settings': () => const SettingsScreen(),
    'driver earnings': () => const DriverEarningsScreen(),
    'city picker': () => Builder(
      builder: (context) => TextButton(
        onPressed: () => showCitySelectionSheet(
          context: context,
          title: tr('Илова кардани шаҳр'),
        ),
        child: const Text('open'),
      ),
    ),
  };
  for (final code in ['ru', 'en']) {
    for (final entry in screens.entries) {
      testWidgets('${entry.key} fits a small screen in $code', (tester) async {
        SharedPreferences.setMockInitialValues({});
        AppLocalizations.language.value = code;
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(MaterialApp(home: entry.value()));
        await tester.pump(const Duration(seconds: 1));
        if (entry.key == 'city picker') {
          await tester.tap(find.text('open'));
          await tester.pumpAndSettle();
        }

        expect(tester.takeException(), isNull);
      });
    }
  }
}

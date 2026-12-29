import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WCAG contrast ratio between two opaque colours.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  tearDown(() => ThemeSetting.dark.value = false);

  test('light theme keeps every colour unchanged', () {
    for (final color in [
      Colors.white,
      Colors.black,
      const Color(0xFF0066FF),
      const Color(0xFFF4F8FF),
    ]) {
      expect(dkBg(color), color);
      expect(dkFg(color), color);
      expect(dkPage(color), color);
      expect(dkLine(color), color);
      expect(dkOn(color), color);
    }
  });

  test('dark theme uses the palette', () {
    ThemeSetting.dark.value = true;

    expect(dkPage(const Color(0xFFF3F8FF)), const Color(0xFF06141B));
    expect(dkBg(Colors.white), const Color(0xFF11212D));
    expect(dkBg(const Color(0xFF0066FF)), const Color(0xFFFCA311));
    expect(dkFg(const Color(0xFF0066FF)), const Color(0xFFFCA311));
    expect(dkFg(const Color(0xFF0F172A)), const Color(0xFFCCD0CF));
    expect(dkFg(const Color(0xFF475569)), const Color(0xFF9BA8AB));
    // Mapping a palette text colour again does not change it.
    expect(dkFg(DarkColors.text), DarkColors.text);
    // Text on the accent stays black, even when mapped twice.
    expect(_contrast(dkOn(Colors.white), DarkColors.accent), greaterThan(7));
    expect(dkFg(dkOn(Colors.white)), dkOn(Colors.white));
  });

  test('card outlines and glows are gone in the dark theme only', () {
    const blue = Color(0xFF3B82F6);
    expect(dkEdge(blue), blue);
    expect(dkShadow(blue), blue);

    ThemeSetting.dark.value = true;
    expect(dkEdge(blue).a, 0);
    expect(dkShadow(blue), DarkColors.background);
    // Hero cards keep two navy shades.
    expect(dkCard(const Color(0xFF0052CC)), DarkColors.card);
    expect(dkCard(const Color(0xFF4D94FF)), DarkColors.popup);
  });

  test('dark text is readable on the page and on cards', () {
    ThemeSetting.dark.value = true;
    for (final color in [
      Colors.black,
      Colors.grey,
      Colors.white,
      const Color(0xFF666666),
      const Color(0xFF94A3B8),
      const Color(0xFF0047B3),
    ]) {
      for (final surface in [DarkColors.background, DarkColors.card]) {
        final shown = Color.alphaBlend(dkFg(color), surface);
        expect(_contrast(shown, surface), greaterThan(4.5), reason: '$color');
      }
    }
  });

  test('every dark picture exists and is bundled', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    ThemeSetting.dark.value = true;
    for (final entry in darkPictures.entries) {
      expect(dkAsset(entry.key), entry.value);
      expect(File(entry.value).existsSync(), isTrue, reason: entry.value);
      expect(pubspec, contains(entry.value));
    }
    ThemeSetting.dark.value = false;
    expect(dkAsset('assets/background.png'), 'assets/background.png');
  });

  test('the theme choice is saved and survives logout', () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeSetting.set(true);
    final prefs = await SharedPreferences.getInstance();
    await AppLocalizations.clearPreferences(prefs);
    ThemeSetting.dark.value = false;
    await ThemeSetting.load();

    expect(ThemeSetting.dark.value, isTrue);
  });

  testWidgets('the settings switch turns the dark theme on', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: ThemeSwitch())),
    );
    await tester.tap(find.byType(Switch));
    await tester.pump();

    expect(ThemeSetting.dark.value, isTrue);
  });
}

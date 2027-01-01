import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/light_glass_theme.dart';
import '../l10n/app_localizations.dart';

/// The Light/Dark setting. Light is the default.
class ThemeSetting {
  static const String key = 'dark_theme';
  static final ValueNotifier<bool> dark = ValueNotifier(false);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    dark.value = prefs.getBool(key) ?? false;
  }

  static Future<void> set(bool value) async {
    dark.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }
}

/// The dark palette: blue-slate shades from #06141B to #CCD0CF, and no other hues.
abstract final class DarkColors {
  static const Color background = Color(0xFF06141B);
  static const Color card = Color(0xFF11212D);

  /// Dialogs, menus and bottom sheets.
  static const Color popup = Color(0xFF253745);
  static const Color accent = Color(0xFFCCD0CF);
  static const Color text = Color(0xFFCCD0CF);
  static const Color textSoft = Color(0xFF9BA8AB);

  /// Fields and tinted areas that sit on a card.
  static const Color raised = Color(0xFF253745);
  static const Color line = Color(0xFF4A5C6A);

  /// The sign-in page background, from top to bottom.
  static const Color signInTop = Color(0xFF06141B);
  static const Color signInMiddle = Color(0xFF11212D);
  static const Color signInBottom = Color(0xFF253745);

  /// Dims the screen behind a pop-up with the page shade, never black.
  static const Color barrier = Color(0xB306141B);

  /// Dark text on the accent. [dkFg] tells it apart from the light theme's
  /// text colours and leaves it alone.
  static const Color onAccent = Color(0xFF06141B);
}

bool get _dark => ThemeSetting.dark.value;

// The functions below take a light-theme colour and return it unchanged in the
// light theme. In the dark theme they return the colour for that role. Passing
// an already dark-theme colour through again does not change it.

/// Page backgrounds as used by the light theme.
const Set<int> _pageColors = {0xF4F8FF, 0xF7F9FD, 0xF8FAFF, 0xF8FAFC};

bool _isAccent(Color color) =>
    color.withValues(alpha: 1) == DarkColors.accent;

bool _isBlue(HSLColor hsl) =>
    hsl.saturation > 0.5 && hsl.hue >= 195 && hsl.hue <= 255;

/// For the background of a bottom sheet, a step lighter than cards.
Color dkPopup(Color color) =>
    _dark ? DarkColors.popup.withValues(alpha: color.a) : color;

/// For surfaces: page, cards, buttons and fills.
Color dkBg(Color color) {
  if (!_dark || color.a == 0 || _isAccent(color)) return color;
  final rgb = color.toARGB32() & 0xFFFFFF;
  if (_pageColors.contains(rgb)) {
    return DarkColors.background.withValues(alpha: color.a);
  }
  final hsl = HSLColor.fromColor(color);
  // Faint white highlights over coloured cards stay as they are.
  if (rgb == 0xFFFFFF && color.a < 0.5) return color;
  if (rgb == 0xFFFFFF) return DarkColors.card.withValues(alpha: color.a);
  if (_isBlue(hsl) && hsl.lightness > 0.3 && hsl.lightness <= 0.72) {
    // A faint blue tint becomes a faint accent tint.
    return DarkColors.accent.withValues(alpha: color.a);
  }
  if (hsl.lightness > 0.72) {
    // Pale tints: keep red, green and amber meaning, otherwise go navy.
    final coloured =
        hsl.saturation > 0.5 && (hsl.hue < 170 || hsl.hue > 300);
    return coloured
        ? hsl.withLightness(0.18).withSaturation(0.55).toColor().withValues(
            alpha: color.a,
          )
        : DarkColors.raised.withValues(alpha: color.a);
  }
  if (hsl.saturation < 0.3 && hsl.lightness > 0.45) {
    return DarkColors.line.withValues(alpha: color.a);
  }
  return color;
}

/// For the colours of a hero card's gradient: blue cards become navy.
Color dkCard(Color color) {
  if (!_dark || color.a == 0) return color;
  final hsl = HSLColor.fromColor(color);
  if (_isBlue(hsl) && hsl.lightness <= 0.72) {
    // The lightest stop is a second navy, so hero cards keep two shades.
    final shade = hsl.lightness > 0.6 ? DarkColors.popup : DarkColors.card;
    return shade.withValues(alpha: color.a);
  }
  return dkBg(color);
}

/// For the surface of a button or other highlighted control.
Color dkAccent(Color color) {
  if (!_dark || color.a == 0) return color;
  final rgb = color.toARGB32() & 0xFFFFFF;
  if (rgb == 0xFFFFFF && color.a < 0.5) return color;
  return DarkColors.accent.withValues(alpha: color.a);
}

/// For text and icons.
Color dkFg(Color color) {
  if (!_dark || color.a == 0 || color == DarkColors.onAccent) return color;
  // Palette text colours pass through unchanged.
  final opaque = color.withValues(alpha: 1);
  if (opaque == DarkColors.text || opaque == DarkColors.textSoft) return color;
  final hsl = HSLColor.fromColor(color);
  final alpha = color.a;
  if (_isBlue(hsl) && hsl.lightness > 0.2 && hsl.lightness <= 0.8) {
    return DarkColors.accent.withValues(alpha: alpha);
  }
  if (hsl.lightness >= 0.85) return color;
  // Black, navy and other near-black text.
  if (hsl.lightness < 0.25 || (hsl.saturation < 0.5 && hsl.lightness < 0.3)) {
    return DarkColors.text.withValues(alpha: alpha < 0.6 ? 0.7 : 1);
  }
  // Greys and muted blue-greys.
  if (hsl.saturation < 0.5) {
    return DarkColors.textSoft.withValues(
      alpha: hsl.lightness > 0.72 ? alpha * 0.65 : alpha,
    );
  }
  // Dark reds and greens need to be lighter on navy.
  return hsl.lightness < 0.5
      ? hsl.withLightness(0.6).toColor().withValues(alpha: alpha)
      : color;
}

/// For text and icons that sit on the accent colour.
Color dkOn(Color color) {
  if (!_dark || color.a == 0) return color;
  return DarkColors.onAccent.withValues(alpha: color.a < 0.5 ? 0.6 : 1);
}

/// For borders and dividers.
Color dkLine(Color color) {
  if (!_dark || color.a == 0 || _isAccent(color)) return color;
  final hsl = HSLColor.fromColor(color);
  if (_isBlue(hsl) && hsl.lightness <= 0.72) {
    return DarkColors.accent.withValues(alpha: color.a);
  }
  if ((color.toARGB32() & 0xFFFFFF) == 0xFFFFFF && color.a < 0.9) {
    return color;
  }
  if (hsl.lightness > 0.6) return DarkColors.line.withValues(alpha: color.a);
  return color;
}

// The same, for colours that may be missing.
Color? dkBgN(Color? color) => color == null ? null : dkBg(color);
Color? dkCardN(Color? color) => color == null ? null : dkCard(color);
Color? dkAccentN(Color? color) => color == null ? null : dkAccent(color);
Color? dkFgN(Color? color) => color == null ? null : dkFg(color);
Color? dkOnN(Color? color) => color == null ? null : dkOn(color);
Color? dkLineN(Color? color) => color == null ? null : dkLine(color);

/// For whole-page backgrounds, which are deep navy in the dark theme.
Color dkPage(Color color) => _dark ? DarkColors.background : color;

/// Blue glows become plain shadows on the dark background.
Color dkShadow(Color color) =>
    _dark ? DarkColors.background.withValues(alpha: color.a) : color;

/// For the outline of a card or label. The dark theme has none: surfaces are
/// told apart by their shade, so nothing looks like neon.
Color dkEdge(Color color) => _dark ? Colors.transparent : color;

/// The sign-in page background: the light colours, or a night blue gradient.
List<Color> dkSignInColors(List<Color> light) => _dark
    ? const [
        DarkColors.signInTop,
        DarkColors.signInMiddle,
        DarkColors.signInBottom,
      ]
    : light;

/// Turns a pale blue-on-white picture into a soft silhouette in the dark
/// theme: its white parts become transparent, so no edge is visible.
Widget dkSilhouette(Widget picture) => _dark
    ? ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0, 0, 0, 0, 155, //
          0, 0, 0, 0, 168, //
          0, 0, 0, 0, 171, //
          -2, 0, 0, 0, 490, //
        ]),
        child: picture,
      )
    : picture;

/// The blue button gradient, accent in the dark theme.
LinearGradient get dkPrimaryGradient => _dark
    ? const LinearGradient(colors: [DarkColors.accent, DarkColors.accent])
    : LightGlassGradients.primary;

/// The dark version of each background picture.
const Map<String, String> darkPictures = {
  'assets/again.jpeg': 'assets/again2.png',
  'assets/alice.png': 'assets/alice2.png',
  'assets/background all.png': 'assets/background all2.png',
  'assets/background.png': 'assets/background2.png',
  'assets/backgroundannounce.png': 'assets/backgroundannounce2.png',
  'assets/informationcar.png': 'assets/informationvar2.png',
  'assets/postannounce.png': 'assets/postannounce2.png',
  'assets/not result.png': 'assets/not result2.png',
  'assets/not announce.png': 'assets/not announce2.png',
  'assets/notannounceyet.png': 'assets/notannounceyet2.png',
  'assets/passenger2.png': 'assets/passenger2_dark.jpg',
  'assets/driver1.png': 'assets/driver1_dark.jpg',
  'assets/position1.png': 'assets/position1_dark.png',
  'assets/position2.png': 'assets/position2_dark.png',
  'assets/position3.png': 'assets/position3_dark.png',
};

/// The picture to show for [light] in the current theme.
String dkAsset(String light) => _dark ? darkPictures[light] ?? light : light;

/// Status bar icons: dark on light screens, light on dark ones.
Brightness get dkIconBrightness =>
    _dark ? Brightness.light : Brightness.dark;

ThemeData buildDarkTheme() {
  final base = buildLightGlassTheme();
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(LightGlassRadius.button),
  );
  OutlineInputBorder border(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: BorderRadius.circular(LightGlassRadius.field),
        borderSide: BorderSide(color: color, width: width),
      );

  return base.copyWith(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: DarkColors.background,
    canvasColor: DarkColors.popup,
    dividerColor: DarkColors.line,
    colorScheme: const ColorScheme.dark(
      primary: DarkColors.accent,
      onPrimary: DarkColors.onAccent,
      secondary: DarkColors.accent,
      onSecondary: DarkColors.onAccent,
      surface: DarkColors.card,
      onSurface: DarkColors.text,
      onSurfaceVariant: DarkColors.textSoft,
      outline: DarkColors.line,
      outlineVariant: DarkColors.line,
    ),
    textTheme: base.textTheme.apply(
      bodyColor: DarkColors.text,
      displayColor: DarkColors.text,
    ),
    iconTheme: const IconThemeData(color: DarkColors.textSoft),
    appBarTheme: base.appBarTheme.copyWith(
      foregroundColor: DarkColors.text,
      titleTextStyle: base.appBarTheme.titleTextStyle?.copyWith(
        color: DarkColors.text,
      ),
      iconTheme: const IconThemeData(color: DarkColors.text),
    ),
    cardTheme: base.cardTheme.copyWith(
      color: DarkColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(LightGlassRadius.card),
      ),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: DarkColors.popup,
      barrierColor: DarkColors.barrier,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(28),
      ),
    ),
    bottomSheetTheme: base.bottomSheetTheme.copyWith(
      modalBarrierColor: DarkColors.barrier,
    ),
    popupMenuTheme: const PopupMenuThemeData(color: DarkColors.popup),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(0, 50),
        elevation: 0,
        backgroundColor: DarkColors.accent,
        foregroundColor: DarkColors.onAccent,
        disabledBackgroundColor: DarkColors.raised,
        disabledForegroundColor: DarkColors.textSoft,
        textStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        shape: buttonShape,
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: DarkColors.accent,
        foregroundColor: DarkColors.onAccent,
      ),
    ),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      fillColor: DarkColors.raised,
      hintStyle: const TextStyle(color: DarkColors.textSoft),
      labelStyle: const TextStyle(color: DarkColors.textSoft),
      focusedBorder: border(DarkColors.accent, 1.5),
      enabledBorder: border(DarkColors.line),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      backgroundColor: DarkColors.raised,
      contentTextStyle: const TextStyle(color: DarkColors.text),
    ),
  );
}

/// Settings switch for the dark theme, used by both settings screens.
class ThemeSwitch extends StatelessWidget {
  const ThemeSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ThemeSetting.dark,
      builder: (context, dark, _) => SwitchListTile(
        value: dark,
        onChanged: ThemeSetting.set,
        secondary: Icon(
          dark ? Icons.dark_mode : Icons.light_mode,
          color: dkFg(LightGlassColors.primaryBlue),
        ),
        title: Text(
          tr('Намуди торик'),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: dkFg(LightGlassColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

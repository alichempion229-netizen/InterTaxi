import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';
import '../widgets/language_selector.dart';
import '../widgets/settings_widgets.dart';
import '../widgets/snow_overlay.dart';
import '../widgets/swim_tabs.dart';

/// Whether the first-launch setup page was already passed.
class FirstSetup {
  static const String key = 'setup_done';

  /// True until [load] finds that the page was never passed.
  static bool done = true;

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    done = prefs.getBool(key) ?? false;
  }

  static Future<void> complete() async {
    done = true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, true);
  }
}

/// Shown once, after the loading screen: language, light or dark, and snow.
class FirstSetupScreen extends StatefulWidget {
  const FirstSetupScreen({super.key, required this.onContinue});

  /// Called once the choices are saved, to open what follows.
  final VoidCallback onContinue;

  @override
  State<FirstSetupScreen> createState() => _FirstSetupScreenState();
}

class _FirstSetupScreenState extends State<FirstSetupScreen> {
  bool _leaving = false;

  Future<void> _continue() async {
    if (_leaving) return;
    _leaving = true;
    try {
      await FirstSetup.complete();
    } catch (error) {
      // The page shows again next time, which is better than staying stuck.
      debugPrint('Could not save the first setup: $error');
    }
    if (!mounted) return;
    widget.onContinue();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: dkPage(const Color(0xFFF4F8FF)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          Image.asset(dkAsset('assets/background.png'), fit: BoxFit.cover),
          const Positioned.fill(child: SnowLayer()),
          SafeArea(
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const SettingsEntrance(order: 0, child: _Welcome()),
                          const SizedBox(height: 28),
                          SettingsEntrance(
                            order: 1,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SettingsLabel(tr('Забони барнома'), neon: true),
                                const NeonFrame(
                                  radius: 28,
                                  child: LanguageSelector(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          SettingsEntrance(
                            order: 2,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SettingsLabel(tr('Намуди барнома'), neon: true),
                                const NeonFrame(
                                  radius: 28,
                                  child: _ModeSelector(),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 20),
                          const SettingsEntrance(
                            order: 3,
                            child: NeonFrame(
                              radius: 24,
                              child: SettingsCard(children: [SnowSwitch()]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                  child: SettingsEntrance(
                    order: 4,
                    child: NeonFrame(
                      radius: 18,
                      child: SizedBox(
                      width: double.infinity,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: dkPrimaryGradient,
                          borderRadius: BorderRadius.circular(18),
                          boxShadow: [
                            BoxShadow(
                              color: dkShadow(const Color(0x550066FF)),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          onPressed: _continue,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.transparent,
                            shadowColor: Colors.transparent,
                            foregroundColor: dkOn(Colors.white),
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(18),
                            ),
                          ),
                          child: Text(
                            tr('Идома додан'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The app icon and the greeting.
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        NeonFrame(
          radius: 22,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(22),
            child: Image.asset('assets/icon.png', width: 84, height: 84),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          tr('Хуш омадед ба\nInterTaxi'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 26,
            height: 1.15,
            fontWeight: FontWeight.w800,
            color: dkFg(AppColors.textPrimary),
            shadows: dkNeonText,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          tr('Барномаро барои худ танзим кунед'),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 14,
            color: dkFg(AppColors.textSecondary),
          ),
        ),
      ],
    );
  }
}

/// Light or dark, chosen with the same swimming tabs as the language.
class _ModeSelector extends StatelessWidget {
  const _ModeSelector();

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: ThemeSetting.dark,
      builder: (context, dark, _) => SwimTabs(
        tabs: [
          (top: const Icon(LucideIcons.sun), name: tr('Равшан')),
          (top: const Icon(LucideIcons.moon), name: tr('Торик')),
        ],
        selected: dark ? 1 : 0,
        onSelected: (i) => ThemeSetting.set(i == 1),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// The winter snow on/off setting. On by default.
class SnowSetting {
  static const String key = 'snow_enabled';
  static final ValueNotifier<bool> enabled = ValueNotifier(true);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    enabled.value = prefs.getBool(key) ?? true;
  }

  static Future<void> set(bool value) async {
    enabled.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }
}

/// Falling snow for a page background, while the setting is on.
class SnowLayer extends StatelessWidget {
  const SnowLayer({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SnowSetting.enabled,
      builder: (context, enabled, _) => enabled
          ? const IgnorePointer(child: RepaintBoundary(child: _Snow()))
          : const SizedBox.shrink(),
    );
  }
}

/// Snow that falls behind [child]: it shows on the page background, and every
/// card, label and button covers it. It takes the whole space it is given and
/// lays [child] out as a [Scaffold] body would.
class SnowBackdrop extends StatelessWidget {
  const SnowBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return SizedBox.expand(
      child: Stack(
        children: [
          const Positioned.fill(child: SnowLayer()),
          child,
        ],
      ),
    );
  }
}

class _Snow extends StatefulWidget {
  const _Snow();

  @override
  State<_Snow> createState() => _SnowState();
}

class _SnowState extends State<_Snow> with WidgetsBindingObserver {
  static const int _flakeCount = 36;
  // About 30 frames a second keeps the work low on weak phones.
  static const Duration _frame = Duration(milliseconds: 33);

  final ValueNotifier<double> _seconds = ValueNotifier(0);
  final List<_Flake> _flakes = _Flake.generate(_flakeCount);
  Timer? _timer;
  bool _visible = true;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // False while another screen fully covers this one.
    _visible = TickerMode.valuesOf(context).enabled;
    _updateTimer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _updateTimer();
  }

  void _updateTimer() {
    if (_visible && _foreground) {
      _timer ??= Timer.periodic(_frame, (_) {
        _seconds.value += _frame.inMilliseconds / 1000;
      });
    } else {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    _seconds.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size.infinite,
      painter: _SnowPainter(_flakes, _seconds),
    );
  }
}

class _Flake {
  const _Flake({
    required this.x,
    required this.y,
    required this.radius,
    required this.fall,
    required this.sway,
    required this.phase,
  });

  final double x; // 0..1 of the width
  final double y; // 0..1 of the height at the start
  final double radius;
  final double fall; // logical pixels per second
  final double sway; // logical pixels
  final double phase;

  static List<_Flake> generate(int count) {
    final random = Random(7);
    return List.generate(count, (_) {
      // Small flakes look farther away, so they fall more slowly.
      final depth = random.nextDouble();
      return _Flake(
        x: random.nextDouble(),
        y: random.nextDouble(),
        radius: 1.3 + depth * 2.2,
        fall: 18 + depth * 32 + random.nextDouble() * 8,
        sway: 6 + random.nextDouble() * 14,
        phase: random.nextDouble() * pi * 2,
      );
    });
  }
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.flakes, this.seconds) : super(repaint: seconds);

  final List<_Flake> flakes;
  final ValueNotifier<double> seconds;

  // A blue rim keeps the flakes visible on the app's light backgrounds.
  static final Paint _halo = Paint()..color = const Color(0x2E5B8FD9);
  static final Paint _core = Paint()..color = const Color(0xD9C4DCFA);

  @override
  void paint(Canvas canvas, Size size) {
    final time = seconds.value;
    final height = size.height + 20;
    for (final flake in flakes) {
      final y = (flake.y * height + flake.fall * time) % height - 10;
      final x =
          flake.x * size.width + sin(time * 0.8 + flake.phase) * flake.sway;
      final center = Offset(x, y);
      canvas.drawCircle(center, flake.radius * 1.6, _halo);
      canvas.drawCircle(center, flake.radius, _core);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) => oldDelegate.flakes != flakes;
}

/// Settings switch for the snow effect, used by both settings screens.
class SnowSwitch extends StatelessWidget {
  const SnowSwitch({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: SnowSetting.enabled,
      builder: (context, enabled, _) => SwitchListTile(
        value: enabled,
        onChanged: SnowSetting.set,
        secondary: Icon(
          LucideIcons.snowflake,
          color: dkFg(AppColors.primaryBlue),
        ),
        title: Text(
          tr('Барфи зимистона'),
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w500,
            color: dkFg(AppColors.textPrimary),
          ),
        ),
      ),
    );
  }
}

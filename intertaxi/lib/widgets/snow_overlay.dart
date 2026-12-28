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
  static const int _flakeCount = 44;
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
    required this.spin,
    required this.crystal,
    required this.opacity,
  });

  final double x; // 0..1 of the width
  final double y; // 0..1 of the height at the start
  final double radius;
  final double fall; // logical pixels per second
  final double sway; // logical pixels
  final double phase;
  final double spin; // radians per second, either way
  final bool crystal; // a six-armed flake, or a far-off speck
  final double opacity;

  static List<_Flake> generate(int count) {
    final random = Random(7);
    return List.generate(count, (i) {
      // Near flakes are bigger, brighter and fall faster; every other one is
      // only a speck far behind them.
      final crystal = i.isEven;
      final depth = random.nextDouble();
      return _Flake(
        x: random.nextDouble(),
        y: random.nextDouble(),
        radius: crystal ? 4 + depth * 5 : 1 + depth * 1.2,
        fall: (crystal ? 22 + depth * 28 : 14 + depth * 14) +
            random.nextDouble() * 8,
        sway: 6 + random.nextDouble() * 16,
        phase: random.nextDouble() * pi * 2,
        spin: (random.nextDouble() - 0.5) * 1.4,
        crystal: crystal,
        opacity: 0.55 + depth * 0.45,
      );
    });
  }
}

/// One snowflake of radius 1: six arms, each with two pairs of side branches.
Path _crystalShape() {
  final path = Path();
  for (var arm = 0; arm < 6; arm++) {
    final angle = arm * pi / 3;
    final along = Offset(cos(angle), sin(angle));
    path
      ..moveTo(0, 0)
      ..lineTo(along.dx, along.dy);
    for (final (at, length) in const [(0.42, 0.34), (0.7, 0.24)]) {
      final root = along * at;
      for (final side in const [-pi / 4, pi / 4]) {
        final tip = root + Offset(cos(angle + side), sin(angle + side)) * length;
        path
          ..moveTo(root.dx, root.dy)
          ..lineTo(tip.dx, tip.dy);
      }
    }
  }
  return path;
}

class _SnowPainter extends CustomPainter {
  _SnowPainter(this.flakes, this.seconds) : super(repaint: seconds);

  final List<_Flake> flakes;
  final ValueNotifier<double> seconds;

  static final Path _crystal = _crystalShape();

  // A blue rim keeps the flakes visible on the app's light backgrounds.
  static const Color _rim = Color(0x595B8FD9);
  static const Color _white = Color(0xFFDCEBFF);

  @override
  void paint(Canvas canvas, Size size) {
    final time = seconds.value;
    final height = size.height + 24;
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    final speck = Paint();

    for (final flake in flakes) {
      final y = (flake.y * height + flake.fall * time) % height - 12;
      final x =
          flake.x * size.width + sin(time * 0.8 + flake.phase) * flake.sway;
      final rim = _rim.withValues(alpha: _rim.a * flake.opacity);
      final white = _white.withValues(alpha: flake.opacity);
      if (!flake.crystal) {
        canvas.drawCircle(
          Offset(x, y),
          flake.radius * 1.6,
          speck..color = rim,
        );
        canvas.drawCircle(Offset(x, y), flake.radius, speck..color = white);
        continue;
      }
      canvas
        ..save()
        ..translate(x, y)
        ..rotate(flake.phase + flake.spin * time)
        ..scale(flake.radius);
      // Widths are divided by the scale to stay the same on screen.
      final width = (0.8 + flake.radius * 0.07) / flake.radius;
      canvas.drawPath(
        _crystal,
        line
          ..color = rim
          ..strokeWidth = width * 2.4,
      );
      canvas.drawPath(
        _crystal,
        line
          ..color = white
          ..strokeWidth = width,
      );
      canvas.restore();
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

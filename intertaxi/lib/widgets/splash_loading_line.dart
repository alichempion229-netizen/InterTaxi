import 'dart:math';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../theme/app_theme.dart';

/// How long the loading screen is shown before the app opens.
const Duration splashDuration = Duration(seconds: 3);

/// A small taxi that drives along a road to a map pin in [splashDuration]. The
/// road behind it lights up and a percentage counts below.
class SplashLoadingLine extends StatefulWidget {
  const SplashLoadingLine({super.key});

  @override
  State<SplashLoadingLine> createState() => _SplashLoadingLineState();
}

class _SplashLoadingLineState extends State<SplashLoadingLine>
    with TickerProviderStateMixin {
  // The road shows real time, so it keeps its speed even when the phone asks
  // for fewer animations.
  late final AnimationController _drive = AnimationController(
    vsync: this,
    duration: splashDuration,
    animationBehavior: AnimationBehavior.preserve,
  )..forward();
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    animationBehavior: AnimationBehavior.preserve,
  )..repeat();
  late final Animation<double> _progress = CurvedAnimation(
    parent: _drive,
    curve: Curves.easeInOutSine,
  );

  @override
  void dispose() {
    _drive.dispose();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = dkFg(AppColors.primaryBlue);
    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            height: 46,
            width: double.infinity,
            child: CustomPaint(
              painter: _RoadPainter(
                progress: _progress,
                motion: _motion,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 8),
          AnimatedBuilder(
            animation: _progress,
            builder: (context, _) => Text(
              '${(_progress.value * 100).round()}%',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                letterSpacing: 1,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoadPainter extends CustomPainter {
  _RoadPainter({
    required this.progress,
    required this.motion,
    required this.color,
  }) : super(repaint: Listenable.merge([progress, motion]));

  final Animation<double> progress;
  final Animation<double> motion;
  final Color color;

  static const double _roadHeight = 10;
  static const double _carWidth = 40;
  static const Color _amber = Color(0xFFFFB300);
  static const Color _tyre = Color(0xFF17233F);

  @override
  void paint(Canvas canvas, Size size) {
    final roadTop = size.height - _roadHeight;
    final roadY = roadTop + _roadHeight / 2;
    // The car starts at the left end and stops just before the pin.
    final carLeft = (size.width - _carWidth - 8) * progress.value;

    _paintRoad(canvas, size, roadTop, carLeft + _carWidth / 2);
    _paintPin(canvas, Offset(size.width - 4, roadTop));
    _paintWind(canvas, carLeft, roadTop);
    // The car bounces a little on the road.
    final bounce = sin(motion.value * pi * 4) * 0.8;
    _paintCar(canvas, Offset(carLeft, roadY - 3 + bounce));
  }

  void _paintRoad(Canvas canvas, Size size, double top, double filledTo) {
    final road = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, top, size.width, _roadHeight),
      const Radius.circular(_roadHeight / 2),
    );
    canvas.drawRRect(road, Paint()..color = color.withValues(alpha: 0.16));

    final filled = Rect.fromLTWH(0, top, filledTo, _roadHeight);
    canvas
      ..save()
      ..clipRRect(road)
      ..drawRect(
        filled,
        Paint()
          ..shader = LinearGradient(
            colors: [color.withValues(alpha: 0.35), color],
          ).createShader(filled),
      );
    // Lane marks move towards the back, so the car seems to drive fast.
    const step = 16.0;
    final mark = Paint()
      ..color = Colors.white.withValues(alpha: 0.85)
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    for (var x = -motion.value * step; x < size.width; x += step) {
      final y = top + _roadHeight / 2;
      canvas.drawLine(Offset(x, y), Offset(x + 7, y), mark);
    }
    canvas.restore();
  }

  void _paintPin(Canvas canvas, Offset foot) {
    // It hops once the car has arrived.
    final arrived = ((progress.value - 0.9) / 0.1).clamp(0.0, 1.0);
    final head = foot.translate(0, -17 - sin(arrived * pi) * 6);
    final paint = Paint()..color = _amber;
    final tail = Path()
      ..moveTo(head.dx - 6, head.dy + 3)
      ..lineTo(head.dx, head.dy + 13)
      ..lineTo(head.dx + 6, head.dy + 3)
      ..close();
    canvas
      ..drawPath(tail, paint)
      ..drawCircle(head, 7, paint)
      ..drawCircle(head, 2.8, Paint()..color = Colors.white);
  }

  void _paintWind(Canvas canvas, double carLeft, double roadTop) {
    for (final (height, length, phase) in const [
      (22.0, 16.0, 0.0),
      (15.0, 11.0, 0.4),
      (8.0, 14.0, 0.7),
    ]) {
      final t = (motion.value + phase) % 1;
      final end = carLeft - 4 - t * 14;
      if (end <= 0) continue;
      canvas.drawLine(
        Offset(max(0, end - length), roadTop - height),
        Offset(end, roadTop - height),
        Paint()
          ..color = color.withValues(alpha: 0.5 * (1 - t))
          ..strokeWidth = 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  /// Draws a side view of a taxi whose wheels touch the road at [origin].
  void _paintCar(Canvas canvas, Offset origin) {
    canvas
      ..save()
      ..translate(origin.dx, origin.dy);

    // Head light.
    const beam = Rect.fromLTWH(38, -15, 22, 12);
    canvas.drawPath(
      Path()
        ..moveTo(39, -11)
        ..lineTo(60, -15)
        ..lineTo(60, -3)
        ..close(),
      Paint()
        ..shader = LinearGradient(
          colors: [
            _amber.withValues(alpha: 0.55),
            _amber.withValues(alpha: 0),
          ],
        ).createShader(beam),
    );

    final body = Paint()..color = color;
    final roof = Path()
      ..moveTo(8, -14)
      ..quadraticBezierTo(12, -24, 18, -24)
      ..lineTo(25, -24)
      ..quadraticBezierTo(30, -23, 34, -14)
      ..close();
    canvas
      ..drawPath(roof, body)
      ..drawRRect(
        RRect.fromRectAndCorners(
          const Rect.fromLTWH(0, -16, _carWidth, 12),
          topLeft: const Radius.circular(6),
          topRight: const Radius.circular(8),
          bottomLeft: const Radius.circular(3),
          bottomRight: const Radius.circular(3),
        ),
        body,
      );

    // Windows and the taxi sign.
    final glass = Paint()..color = Colors.white.withValues(alpha: 0.92);
    canvas
      ..drawPath(
        Path()
          ..moveTo(12, -15)
          ..quadraticBezierTo(14, -21.5, 18, -21.5)
          ..lineTo(20, -21.5)
          ..lineTo(20, -15)
          ..close(),
        glass,
      )
      ..drawPath(
        Path()
          ..moveTo(22, -21.5)
          ..lineTo(25, -21.5)
          ..quadraticBezierTo(28, -20.5, 30, -15)
          ..lineTo(22, -15)
          ..close(),
        glass,
      )
      ..drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(17, -28, 9, 4.5),
          const Radius.circular(1.5),
        ),
        Paint()..color = _amber,
      )
      ..drawCircle(const Offset(37.5, -11), 1.8, Paint()..color = _amber);

    // Wheels, with a spoke that shows them turning.
    final angle = motion.value * 2 * pi;
    final spoke = Offset(cos(angle), sin(angle)) * 2.6;
    for (final x in const [9.0, 31.0]) {
      final centre = Offset(x, -4);
      canvas
        ..drawCircle(centre, 5.5, Paint()..color = _tyre)
        ..drawCircle(centre, 3, Paint()..color = Colors.white)
        ..drawLine(
          centre - spoke,
          centre + spoke,
          Paint()
            ..color = _tyre
            ..strokeWidth = 1.2,
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RoadPainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.progress != progress ||
      oldDelegate.motion != motion;
}

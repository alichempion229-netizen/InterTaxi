import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../theme/app_theme.dart';

/// How long the loading screen is shown before the app opens.
const Duration splashDuration = Duration(seconds: 3);

/// A thin line that fills up once in [splashDuration], with a glowing tip and
/// a light that keeps running along the filled part.
class SplashLoadingLine extends StatefulWidget {
  const SplashLoadingLine({super.key});

  @override
  State<SplashLoadingLine> createState() => _SplashLoadingLineState();
}

class _SplashLoadingLineState extends State<SplashLoadingLine>
    with TickerProviderStateMixin {
  // The line shows real time, so it keeps its speed even when the phone asks
  // for fewer animations.
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: splashDuration,
    animationBehavior: AnimationBehavior.preserve,
  )..forward();
  late final AnimationController _light = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    animationBehavior: AnimationBehavior.preserve,
  )..repeat();
  late final Animation<double> _progress = CurvedAnimation(
    parent: _fill,
    curve: Curves.easeInOutSine,
  );

  @override
  void dispose() {
    _fill.dispose();
    _light.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: SizedBox(
        height: 24,
        width: double.infinity,
        child: CustomPaint(
          painter: _LoadingLinePainter(
            progress: _progress,
            light: _light,
            color: dkFg(AppColors.primaryBlue),
          ),
        ),
      ),
    );
  }
}

class _LoadingLinePainter extends CustomPainter {
  static const double _thickness = 4;

  final Animation<double> progress;
  final Animation<double> light;
  final Color color;

  _LoadingLinePainter({
    required this.progress,
    required this.light,
    required this.color,
  }) : super(repaint: Listenable.merge([progress, light]));

  @override
  void paint(Canvas canvas, Size size) {
    const radius = Radius.circular(_thickness / 2);
    final top = (size.height - _thickness) / 2;
    final track = Rect.fromLTWH(0, top, size.width, _thickness);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, radius),
      Paint()..color = color.withValues(alpha: 0.16),
    );

    final end = size.width * progress.value;
    if (end < _thickness) return;
    final filled = Rect.fromLTWH(0, top, end, _thickness);
    final filledShape = RRect.fromRectAndRadius(filled, radius);
    canvas.drawRRect(
      filledShape,
      Paint()
        ..shader = LinearGradient(
          colors: [color.withValues(alpha: 0.45), color],
        ).createShader(filled),
    );

    // The light runs from before the start to past the tip.
    final lightWidth = size.width * 0.28;
    final lightRect = Rect.fromLTWH(
      -lightWidth + (end + lightWidth) * light.value,
      top,
      lightWidth,
      _thickness,
    );
    canvas
      ..save()
      ..clipRRect(filledShape)
      ..drawRect(
        lightRect,
        Paint()
          ..shader = LinearGradient(
            colors: [
              Colors.white.withValues(alpha: 0),
              Colors.white.withValues(alpha: 0.85),
              Colors.white.withValues(alpha: 0),
            ],
          ).createShader(lightRect),
      )
      ..restore();

    final tip = Offset(end - _thickness / 2, size.height / 2);
    canvas
      ..drawCircle(
        tip,
        8,
        Paint()
          ..color = color.withValues(alpha: 0.45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawCircle(tip, 3.5, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LoadingLinePainter oldDelegate) =>
      oldDelegate.color != color ||
      oldDelegate.progress != progress ||
      oldDelegate.light != light;
}

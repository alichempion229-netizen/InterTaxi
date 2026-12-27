import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../theme/app_theme.dart';

/// How long the loading screen is shown before the app opens.
const Duration splashDuration = Duration(seconds: 3);

/// A hairline that fills once in [splashDuration], with a soft glow at its head
/// and a small percentage below.
class SplashLoadingLine extends StatefulWidget {
  const SplashLoadingLine({super.key});

  @override
  State<SplashLoadingLine> createState() => _SplashLoadingLineState();
}

class _SplashLoadingLineState extends State<SplashLoadingLine>
    with SingleTickerProviderStateMixin {
  // The line shows real time, so it keeps its speed even when the phone asks
  // for fewer animations.
  late final AnimationController _fill = AnimationController(
    vsync: this,
    duration: splashDuration,
    animationBehavior: AnimationBehavior.preserve,
  )..forward();
  late final Animation<double> _progress = CurvedAnimation(
    parent: _fill,
    curve: Curves.easeInOutCubic,
  );

  @override
  void dispose() {
    _fill.dispose();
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
            height: 12,
            width: double.infinity,
            child: CustomPaint(painter: _LinePainter(_progress, color)),
          ),
          const SizedBox(height: 10),
          AnimatedBuilder(
            animation: _progress,
            builder: (context, _) => Text(
              '${(_progress.value * 100).round()}%',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w500,
                letterSpacing: 3,
                color: color.withValues(alpha: 0.7),
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.progress, this.color) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  static const double _thickness = 3;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = Radius.circular(_thickness / 2);
    final top = (size.height - _thickness) / 2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(0, top, size.width, _thickness),
        radius,
      ),
      Paint()..color = color.withValues(alpha: 0.12),
    );

    final end = size.width * progress.value;
    if (end < _thickness) return;
    final filled = Rect.fromLTWH(0, top, end, _thickness);
    canvas.drawRRect(
      RRect.fromRectAndRadius(filled, radius),
      Paint()
        ..shader = LinearGradient(
          colors: [color.withValues(alpha: 0.15), color],
        ).createShader(filled),
    );
    canvas.drawCircle(
      Offset(end - _thickness / 2, size.height / 2),
      4,
      Paint()
        ..color = color.withValues(alpha: 0.55)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
  }

  @override
  bool shouldRepaint(_LinePainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}

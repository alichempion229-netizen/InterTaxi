import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show PathMetric;
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import '../constants/app_constants.dart';
import '../utils/app_route.dart';
import 'registration_screen.dart';

const double _videoSize = 160;

/// InterTaxi Premium Splash Screen
/// Modern light minimalist design with animated intercity roads
class SplashScreen extends StatefulWidget {
  final VoidCallback? onInitializationComplete;
  final Duration minDisplayTime;

  const SplashScreen({
    super.key,
    this.onInitializationComplete,
    this.minDisplayTime = AppConstants.splashMinDisplayTime,
  });

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with TickerProviderStateMixin {
  late AnimationController _entryController;
  late AnimationController _roadFlowController;
  late Animation<double> _fadeAnimation;
  late Animation<double> _scaleAnimation;

  bool _isInitialized = false;
  bool _canNavigate = false;
  DateTime? _startTime;
  late final VideoPlayerController _taxiVideoController;

  // Brand palette matching Variant 02 Light
  static const Color _bgColor = Color(0xFFF7F7F5);
  static const Color _brandBlue = Color(0xFF0A4CE6);
  static const Color _darkInk = Color(0xFF111318);
  static const Color _subtitleGray = Color(0xFF5A606E);

  @override
  void initState() {
    super.initState();
    _startTime = DateTime.now();
    _taxiVideoController = VideoPlayerController.asset(
      'assets/taxi-brake.mp4',
    );
    _initializeTaxiVideo();
    _setupAnimations();
    _startInitialization();
  }

  Future<void> _initializeTaxiVideo() async {
    try {
      await _taxiVideoController.initialize();
      if (!mounted) return;
      await _taxiVideoController.setLooping(true);
      await _taxiVideoController.setVolume(0);
      await _taxiVideoController.play();
      setState(() {});
    } catch (e) {
      debugPrint('Taxi video failed to load: $e');
    }
  }

  void _setupAnimations() {
    _entryController = AnimationController(
      duration: AppConstants.splashAnimationDuration,
      vsync: this,
    );

    _fadeAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: AppConstants.logoFadeCurve,
      ),
    );

    _scaleAnimation = Tween<double>(
      begin: AppConstants.logoScaleStart,
      end: AppConstants.logoScaleEnd,
    ).animate(
      CurvedAnimation(
        parent: _entryController,
        curve: AppConstants.logoScaleCurve,
      ),
    );

    // Continuous smooth loop for road dash flow
    _roadFlowController = AnimationController(
      duration: const Duration(milliseconds: 2400),
      vsync: this,
    )..repeat();

    _entryController.forward();
  }

  Future<void> _startInitialization() async {
    // Simulate app initialization (replace with actual initialization logic)
    await Future.delayed(const Duration(milliseconds: 500));

    if (mounted) {
      setState(() {
        _isInitialized = true;
      });

      // Check if minimum display time has passed
      _checkNavigation();
    }
  }

  void _checkNavigation() {
    if (!_isInitialized || _canNavigate) return;

    final elapsed = DateTime.now().difference(_startTime!);
    final remainingTime = widget.minDisplayTime - elapsed;

    if (remainingTime <= Duration.zero) {
      _navigateToHome();
    } else {
      Future.delayed(remainingTime, _navigateToHome);
    }
  }

  void _navigateToHome() {
    if (_canNavigate || !mounted) return;

    setState(() {
      _canNavigate = true;
    });

    // Navigate to registration screen
    AppRoute.replace<void, void>(context, const RegistrationScreen());

    // Also call the callback if provided
    widget.onInitializationComplete?.call();
  }

  @override
  void dispose() {
    _entryController.dispose();
    _roadFlowController.dispose();
    _taxiVideoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bgColor,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Animated curved roads in background
          AnimatedBuilder(
            animation: Listenable.merge([_entryController, _roadFlowController]),
            builder: (context, _) {
              return CustomPaint(
                painter: _AnimatedRoadsPainter(
                  flowProgress: _roadFlowController.value,
                  entryProgress: _fadeAnimation.value,
                  brandBlue: _brandBlue,
                  videoSize: _videoSize,
                ),
              );
            },
          ),

          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final height = constraints.maxHeight;
                final route = Path()
                  ..moveTo(width * 0.42, height + 20)
                  ..cubicTo(
                    width * 0.44,
                    height * 0.775,
                    width * 0.69,
                    height * 0.685,
                    width + 24,
                    height * 0.685,
                  );
                final metric = route.computeMetrics().first;
                final tangent = metric.getTangentForOffset(
                  metric.length * 0.26,
                );
                if (tangent == null) return const SizedBox.shrink();
                final alignment = Alignment(
                  tangent.position.dx / (width / 2) - 1,
                  tangent.position.dy / (height / 2) - 1,
                );
                return Align(
                  alignment: alignment,
                  child: ClipOval(
                    child: Container(
                      width: _videoSize,
                      height: _videoSize,
                      color: const Color(0xFFFFFFFF),
                      child: _taxiVideoController.value.isInitialized
                          ? FittedBox(
                              fit: BoxFit.contain,
                              child: SizedBox(
                                width: _taxiVideoController.value.size.width,
                                height: _taxiVideoController.value.size.height,
                                child: VideoPlayer(_taxiVideoController),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ),
                );
              },
            ),
          ),

          // Centered Logo, Brand Wordmark & Tagline
          SafeArea(
            child: Align(
              alignment: const Alignment(0, -0.12),
              child: FadeTransition(
                opacity: _fadeAnimation,
                child: ScaleTransition(
                  scale: _scaleAnimation,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: _brandBlue.withValues(alpha: 0.16),
                                blurRadius: 24,
                                offset: const Offset(0, 10),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(28),
                            child: Image.asset(
                              'assets/icon.png',
                              width: 108,
                              height: 108,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),

                        // Two-tone "InterTaxi" wordmark
                        Container(
                          decoration: BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: _brandBlue.withValues(alpha: 0.28),
                                blurRadius: 28,
                                spreadRadius: 2,
                                offset: const Offset(0, 12),
                              ),
                            ],
                          ),
                          child: RichText(
                            textAlign: TextAlign.center,
                            text: const TextSpan(
                              style: TextStyle(
                                fontSize: 36,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.8,
                                height: 1.1,
                              ),
                              children: [
                                TextSpan(
                                  text: 'Inter',
                                  style: TextStyle(color: _darkInk),
                                ),
                                TextSpan(
                                  text: 'Taxi',
                                  style: TextStyle(color: _brandBlue),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Minimalist subtitle / tagline
                        const Text(
                          'Сафари осон ва боэътимод',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w500,
                            color: _subtitleGray,
                            letterSpacing: 0.1,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnimatedRoadsPainter extends CustomPainter {
  final double flowProgress;
  final double entryProgress;
  final Color brandBlue;
  final double videoSize;

  const _AnimatedRoadsPainter({
    required this.flowProgress,
    required this.entryProgress,
    required this.brandBlue,
    required this.videoSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    final roadEdgePaint = Paint()
      ..color = brandBlue.withValues(alpha: 0.78 * entryProgress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;

    final dashPaint = Paint()
      ..color = brandBlue.withValues(alpha: 0.85 * entryProgress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round;

    // ---------------------------------------------------------
    // 1. TOP-LEFT CURVED HIGHWAY
    // ---------------------------------------------------------
    final topOuter = Path()
      ..moveTo(-24, h * 0.25)
      ..cubicTo(w * 0.28, h * 0.25, w * 0.45, h * 0.12, w * 0.48, -20);

    final topInner = Path()
      ..moveTo(-24, h * 0.16)
      ..cubicTo(w * 0.16, h * 0.16, w * 0.28, h * 0.08, w * 0.30, -20);

    final topCenter = Path()
      ..moveTo(-24, h * 0.205)
      ..cubicTo(w * 0.22, h * 0.205, w * 0.365, h * 0.10, w * 0.39, -20);

    canvas.drawPath(topOuter, roadEdgePaint);
    canvas.drawPath(topInner, roadEdgePaint);
    _drawAnimatedDashedPath(
      canvas,
      topCenter,
      dashPaint,
      dashLength: 14,
      gapLength: 12,
      phase: flowProgress * 26,
    );

    // ---------------------------------------------------------
    // 2. BOTTOM-RIGHT CURVED HIGHWAY
    // ---------------------------------------------------------
    final bottomOuter = Path()
      ..moveTo(w * 0.30, h + 20)
      ..cubicTo(w * 0.32, h * 0.73, w * 0.62, h * 0.63, w + 24, h * 0.63);

    final bottomInner = Path()
      ..moveTo(w * 0.54, h + 20)
      ..cubicTo(w * 0.56, h * 0.82, w * 0.76, h * 0.74, w + 24, h * 0.74);

    final bottomCenter = Path()
      ..moveTo(w * 0.42, h + 20)
      ..cubicTo(w * 0.44, h * 0.775, w * 0.69, h * 0.685, w + 24, h * 0.685);

    canvas.drawPath(bottomOuter, roadEdgePaint);
    canvas.drawPath(bottomInner, roadEdgePaint);
    _drawAnimatedDashedPath(
      canvas,
      bottomCenter,
      dashPaint,
      dashLength: 14,
      gapLength: 12,
      // Moves upward along the route toward the center
      phase: flowProgress * 26,
    );

    // ---------------------------------------------------------
    // 3. White video backing on the lower road
    // ---------------------------------------------------------
    final centerMetric = bottomCenter.computeMetrics().first;
    final nodeTangent =
        centerMetric.getTangentForOffset(centerMetric.length * 0.26);

    if (nodeTangent != null) {
      final nodeCenter = nodeTangent.position;
      canvas.drawCircle(
        nodeCenter,
        videoSize / 2,
        Paint()..color = const Color(0xFFFFFFFF),
      );
    }
  }

  void _drawAnimatedDashedPath(
    Canvas canvas,
    Path path,
    Paint paint, {
    required double dashLength,
    required double gapLength,
    required double phase,
  }) {
    final totalStep = dashLength + gapLength;
    final normalizedPhase = phase % totalStep;

    for (final PathMetric metric in path.computeMetrics()) {
      double distance = -totalStep + normalizedPhase;
      while (distance < metric.length) {
        final start = math.max(0.0, distance);
        final end = math.min(metric.length, distance + dashLength);
        if (end > start) {
          canvas.drawPath(metric.extractPath(start, end), paint);
        }
        distance += totalStep;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AnimatedRoadsPainter oldDelegate) {
    return oldDelegate.flowProgress != flowProgress ||
        oldDelegate.entryProgress != entryProgress ||
        oldDelegate.brandBlue != brandBlue;
  }
}

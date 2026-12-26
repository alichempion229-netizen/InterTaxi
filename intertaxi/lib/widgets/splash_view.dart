import 'package:flutter/material.dart';

const Color splashBackgroundColor = Color(0xFFF7F9FD);

class SplashView extends StatelessWidget {
  final Animation<double> logoAnimation;
  final Animation<double> titleAnimation;
  final Animation<double> subtitleAnimation;
  final VoidCallback onAnimationFirstFrame;

  const SplashView({
    super.key,
    required this.logoAnimation,
    required this.titleAnimation,
    required this.subtitleAnimation,
    required this.onAnimationFirstFrame,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: Image.asset(
              'assets/alice.png',
              fit: BoxFit.cover,
              alignment: Alignment.center,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) return child;
                return const ColoredBox(color: splashBackgroundColor);
              },
            ),
          ),
        ),
        Align(
          alignment: const Alignment(0, -0.05),
          child: LayoutBuilder(
            builder: (context, _) {
              final iconSize = MediaQuery.sizeOf(context).width * 0.25;
              final titleSize = iconSize * 0.5;
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FadeTransition(
                        opacity: logoAnimation,
                        child: ScaleTransition(
                          scale: Tween<double>(begin: 0.88, end: 1).animate(logoAnimation),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(iconSize * 0.22),
                            child: Image.asset(
                              'assets/icon.png',
                              width: iconSize,
                              height: iconSize,
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: MediaQuery.sizeOf(context).width * 0.05),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FadeTransition(
                            opacity: titleAnimation,
                            child: SlideTransition(
                              position: Tween<Offset>(begin: const Offset(0, 0.35), end: Offset.zero).animate(titleAnimation),
                              child: RichText(
                                text: TextSpan(
                                  style: TextStyle(fontSize: titleSize, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                                  children: const [
                                    TextSpan(text: 'Inter', style: TextStyle(color: Color(0xFF0B1B3A))),
                                    TextSpan(text: 'Taxi', style: TextStyle(color: Color(0xFF1457F0))),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          FadeTransition(
                            opacity: subtitleAnimation,
                            child: SlideTransition(
                              position: Tween<Offset>(begin: const Offset(0, 0.67), end: Offset.zero).animate(subtitleAnimation),
                              child: Text(
                                '\u0421\u0430\u0444\u0430\u0440\u0438 \u043e\u0441\u043e\u043d \u0432\u0430 \u0431\u043e\u044d\u044a\u0442\u0438\u043c\u043e\u0434',
                                style: TextStyle(fontSize: titleSize * 0.4, fontWeight: FontWeight.w500, color: Color(0xFF3D4F66)),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        Positioned(
          left: MediaQuery.sizeOf(context).width * 0.1,
          right: MediaQuery.sizeOf(context).width * 0.1,
          bottom: MediaQuery.sizeOf(context).height * 0.06,
          child: SafeArea(
            top: false,
            child: Center(
              child: RepaintBoundary(
                child: _OneShotSplashAnimation(
                  animation: logoAnimation,
                  width: MediaQuery.sizeOf(context).width * 0.8,
                  onFirstFrame: onAnimationFirstFrame,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _OneShotSplashAnimation extends StatefulWidget {
  final Animation<double> animation;
  final double width;
  final VoidCallback onFirstFrame;

  const _OneShotSplashAnimation({
    required this.animation,
    required this.width,
    required this.onFirstFrame,
  });

  @override
  State<_OneShotSplashAnimation> createState() => _OneShotSplashAnimationState();
}

class _OneShotSplashAnimationState extends State<_OneShotSplashAnimation> {
  static const int _lastFrameIndex = 209;
  bool _firstFrameReported = false;
  bool _lastFrameReached = false;
  bool _fadeComplete = false;
  bool _started = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    widget.animation.addListener(_removeFadeWhenComplete);
    widget.animation.addListener(_startWhenVisible);
    _removeFadeWhenComplete();
    _startWhenVisible();
  }

  void _startWhenVisible() {
    if (_started || widget.animation.value <= 0) return;
    _started = true;
    widget.animation.removeListener(_startWhenVisible);
    setState(() => _playing = true);
  }

  void _removeFadeWhenComplete() {
    if (_fadeComplete || widget.animation.value < 1) return;
    widget.animation.removeListener(_removeFadeWhenComplete);
    setState(() => _fadeComplete = true);
  }

  void _reportFirstFrame() {
    if (_firstFrameReported) return;
    _firstFrameReported = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFirstFrame();
    });
  }

  void _holdLastFrame() {
    if (_lastFrameReached) return;
    _lastFrameReached = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _lastFrameReached = true);
    });
  }

  @override
  void didUpdateWidget(covariant _OneShotSplashAnimation oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation && !_fadeComplete) {
      oldWidget.animation.removeListener(_removeFadeWhenComplete);
      widget.animation.addListener(_removeFadeWhenComplete);
      _removeFadeWhenComplete();
    }
    if (oldWidget.animation != widget.animation && !_started) {
      oldWidget.animation.removeListener(_startWhenVisible);
      widget.animation.addListener(_startWhenVisible);
      _startWhenVisible();
    }
  }

  @override
  void dispose() {
    widget.animation.removeListener(_removeFadeWhenComplete);
    widget.animation.removeListener(_startWhenVisible);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = Image.asset(
      'assets/splash_anim.webp',
      width: widget.width,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.low,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (_playing && frame != null) {
          _reportFirstFrame();
          if (frame > 0 && frame == _lastFrameIndex) _holdLastFrame();
        }
        return child;
      },
      errorBuilder: (context, error, stackTrace) => const SizedBox.shrink(),
    );
    return TickerMode(
      enabled: _playing && !_lastFrameReached,
      child: _fadeComplete
          ? image
          : FadeTransition(
              opacity: widget.animation,
              child: image,
            ),
    );
  }
}

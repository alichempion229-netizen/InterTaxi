import 'package:intertaxi/widgets/snow_overlay.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:flutter/material.dart';

import 'holiday_decorations.dart';
import 'splash_loading_line.dart';

const Color splashBackgroundColor = Color(0xFFF7F9FD);

class SplashView extends StatelessWidget {
  final Animation<double> logoAnimation;
  final Animation<double> titleAnimation;
  final Animation<double> subtitleAnimation;

  const SplashView({
    super.key,
    required this.logoAnimation,
    required this.titleAnimation,
    required this.subtitleAnimation,
  });

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned.fill(
          child: RepaintBoundary(
            child: Image.asset(
              dkAsset('assets/alice.png'),
              fit: BoxFit.cover,
              alignment: Alignment.center,
              gaplessPlayback: true,
              filterQuality: FilterQuality.low,
              frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                if (wasSynchronouslyLoaded || frame != null) return child;
                return ColoredBox(color: dkPage(splashBackgroundColor));
              },
            ),
          ),
        ),
        const Positioned.fill(child: SnowLayer()),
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
                          child: Stack(
                            // The cap sticks out over the corner of the logo.
                            clipBehavior: Clip.none,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(iconSize * 0.22),
                                child: Image.asset(
                                  'assets/icon.png',
                                  width: iconSize,
                                  height: iconSize,
                                  fit: BoxFit.cover,
                                ),
                              ),
                              Positioned(
                                top: -iconSize * 0.32,
                                left: -iconSize * 0.16,
                                child: Transform.rotate(
                                  angle: -0.22,
                                  child: NewYearHat(width: iconSize * 0.72),
                                ),
                              ),
                            ],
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
                              child: SnowCappedText(
                                text: TextSpan(
                                  style: TextStyle(fontSize: titleSize, fontWeight: FontWeight.w800, letterSpacing: -0.5),
                                  children: [
                                    TextSpan(text: 'Inter', style: TextStyle(color: dkFg(const Color(0xFF0B1B3A)))),
                                    TextSpan(text: 'Taxi', style: TextStyle(color: dkFg(const Color(0xFF1457F0)))),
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
                                tr('Сафари осон ва боэътимод'),
                                style: TextStyle(fontSize: titleSize * 0.4, fontWeight: FontWeight.w500, color: dkFg(const Color(0xFF3D4F66))),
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
          left: MediaQuery.sizeOf(context).width * 0.16,
          right: MediaQuery.sizeOf(context).width * 0.16,
          bottom: MediaQuery.sizeOf(context).height * 0.1,
          child: const SafeArea(top: false, child: SplashLoadingLine()),
        ),
      ],
    );
  }
}

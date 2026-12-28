import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';

/// Changes between light and dark through a short blur, as Telegram does.
///
/// A picture of the old look covers [child] while the new one is built
/// underneath. It blurs and dissolves, so nothing flickers or cuts.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  static const Duration duration = Duration(milliseconds: 320);

  /// How soft the old look gets before it is gone.
  static const double blur = 18;

  final Widget child;

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _page = GlobalKey();
  late final AnimationController _spread;

  ui.Image? _before;

  /// Lets a newer change take over from one that is still running.
  int _change = 0;

  @override
  void initState() {
    super.initState();
    _spread = AnimationController(vsync: this, duration: ThemeReveal.duration);
    ThemeSetting.dark.addListener(_reveal);
  }

  @override
  void dispose() {
    ThemeSetting.dark.removeListener(_reveal);
    _spread.dispose();
    _before?.dispose();
    super.dispose();
  }

  Future<void> _reveal() async {
    // Phones set to reduce motion switch at once.
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) return;
    final page = _page.currentContext?.findRenderObject();
    if (page is! RenderRepaintBoundary) return;

    // Nothing is repainted yet, so this is still the old look.
    final ui.Image picture;
    try {
      picture = page.toImageSync(
        pixelRatio: View.of(context).devicePixelRatio,
      );
    } catch (error) {
      debugPrint('Theme animation skipped: $error');
      return;
    }

    final change = ++_change;
    final old = _before;
    _spread.value = 0;
    setState(() => _before = picture);
    _disposeLater(old);

    // The new backgrounds are decoded behind the old picture, so they do not
    // pop in halfway through.
    await Future.wait([
      for (final asset in darkPictures.keys)
        precacheImage(AssetImage(dkAsset(asset)), context, onError: (_, _) {}),
    ]).timeout(const Duration(milliseconds: 120), onTimeout: () => const []);
    if (!mounted || change != _change) return;
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || change != _change) return;

    await _spread.forward(from: 0).orCancel.catchError((Object _) {});
    if (!mounted || change != _change) return;
    final done = _before;
    setState(() => _before = null);
    _disposeLater(done);
  }

  /// After the frame that stops painting it.
  void _disposeLater(ui.Image? image) {
    if (image == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => image.dispose());
  }

  @override
  Widget build(BuildContext context) {
    final before = _before;
    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(key: _page, child: widget.child),
        if (before != null)
          IgnorePointer(
            key: const ValueKey('theme-reveal'),
            child: AnimatedBuilder(
              animation: _spread,
              builder: (context, picture) {
                final t = _spread.value;
                // It blurs quickly first, then dissolves into the new look.
                final sigma =
                    ThemeReveal.blur * Curves.easeOut.transform(t);
                return Opacity(
                  opacity: 1 - Curves.easeInOut.transform(t),
                  child: ImageFiltered(
                    enabled: sigma > 0,
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: sigma,
                      sigmaY: sigma,
                      tileMode: TileMode.clamp,
                    ),
                    child: picture,
                  ),
                );
              },
              child: RawImage(image: before, fit: BoxFit.fill),
            ),
          ),
      ],
    );
  }
}

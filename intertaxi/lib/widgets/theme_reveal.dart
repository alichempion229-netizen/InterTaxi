import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../theme/app_theme.dart';

/// Changes between light and dark with a circle that starts at the finger.
///
/// Going dark, the night spreads out from the tap. Going light, the night
/// draws back into it. A picture of the old look covers [child] while the new
/// one is built underneath, so nothing flickers.
class ThemeReveal extends StatefulWidget {
  const ThemeReveal({super.key, required this.child});

  static const Duration duration = Duration(milliseconds: 600);

  final Widget child;

  @override
  State<ThemeReveal> createState() => _ThemeRevealState();
}

class _ThemeRevealState extends State<ThemeReveal>
    with SingleTickerProviderStateMixin {
  final GlobalKey _page = GlobalKey();
  late final AnimationController _spread;
  late final Animation<double> _progress;

  Offset? _lastTap;
  ui.Image? _before;
  Offset? _origin;
  bool _toDark = false;

  /// Lets a newer change take over from one that is still running.
  int _change = 0;

  @override
  void initState() {
    super.initState();
    _spread = AnimationController(vsync: this, duration: ThemeReveal.duration);
    _progress = CurvedAnimation(parent: _spread, curve: Curves.easeInOutCubic);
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
    setState(() {
      _before = picture;
      _origin = _lastTap;
      _toDark = ThemeSetting.dark.value;
    });
    _disposeLater(old);

    // The new backgrounds are decoded behind the old picture, so they do not
    // pop in halfway through.
    await Future.wait([
      for (final asset in darkPictures.keys)
        precacheImage(AssetImage(dkAsset(asset)), context, onError: (_, _) {}),
    ]).timeout(const Duration(milliseconds: 300), onTimeout: () => const []);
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
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) => _lastTap = event.localPosition,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _page, child: widget.child),
          if (before != null)
            IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('theme-reveal'),
                painter: _RevealPainter(before, _progress, _origin, _toDark),
              ),
            ),
        ],
      ),
    );
  }
}

class _RevealPainter extends CustomPainter {
  _RevealPainter(this.before, this.progress, this.origin, this.toDark)
    : super(repaint: progress);

  final ui.Image before;
  final Animation<double> progress;
  final Offset? origin;
  final bool toDark;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = origin ?? size.center(Offset.zero);
    // Far enough to reach the farthest corner.
    final reach = Offset(
      max(centre.dx, size.width - centre.dx),
      max(centre.dy, size.height - centre.dy),
    ).distance;
    final radius = reach * (toDark ? progress.value : 1 - progress.value);
    final circle = Rect.fromCircle(center: centre, radius: radius);
    final clip = Path()..addOval(circle);
    if (toDark) {
      // The old page stays outside the growing circle.
      clip
        ..addRect(Offset.zero & size)
        ..fillType = PathFillType.evenOdd;
    }
    canvas.clipPath(clip);
    canvas.drawImageRect(
      before,
      Offset.zero & Size(before.width.toDouble(), before.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(_RevealPainter oldDelegate) =>
      oldDelegate.before != before || oldDelegate.toDark != toDark;
}

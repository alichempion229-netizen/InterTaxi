import 'dart:math';

import 'package:intertaxi/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class AppNavItem {
  final IconData icon;
  final IconData? selectedIcon;
  final String label;

  const AppNavItem({
    required this.icon,
    this.selectedIcon,
    required this.label,
  });
}

class AppBottomNav extends StatelessWidget {
  final List<AppNavItem> items;
  final int currentIndex;
  final ValueChanged<int> onTap;

  const AppBottomNav({
    super.key,
    required this.items,
    required this.currentIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final safeIndex = currentIndex.clamp(0, items.length - 1).toInt();
    const panelHeight = 76.0;
    const iconAreaHeight = 44.0;
    const labelGap = 2.0;
    const labelHeight = 15.0;
    final circleSize = items.length <= 4 ? 44.0 : 40.0;
    final iconSize = items.length <= 4 ? 24.0 : 22.0;
    final circleTop =
        (panelHeight - iconAreaHeight - labelGap - labelHeight) / 2 +
        (iconAreaHeight - circleSize) / 2;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
        child: Container(
          height: panelHeight,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [dkCard(Color(0xFFFFFFFF)), dkCard(Color(0xFFEAF3FF))],
            ),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(
              color: dkLine(Color(0xFF3B82F6)),
              width: 1.2,
            ),
            boxShadow: [
              BoxShadow(
                color: dkAccent(const Color(0x403B82F6)),
                blurRadius: 18,
                offset: Offset.zero,
              ),
              BoxShadow(
                color: dkAccent(const Color(0x1F3B82F6)),
                blurRadius: 30,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final slotWidth = constraints.maxWidth / items.length;
              return Stack(
                children: [
                  Positioned.fill(
                    child: _SwimmingButton(
                      index: safeIndex,
                      slotWidth: slotWidth,
                      size: circleSize,
                      top: circleTop,
                    ),
                  ),
                  Row(
                    children: [
                      for (var index = 0; index < items.length; index++)
                        Expanded(
                          child: _AppNavButton(
                            item: items[index],
                            selected: index == safeIndex,
                            panelHeight: panelHeight,
                            iconAreaHeight: iconAreaHeight,
                            labelGap: labelGap,
                            iconSize: iconSize,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onTap(index);
                            },
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// The round button behind the selected icon. It flows to the next tab like
/// liquid: a drop runs ahead and springs into place, its tail follows on a thin
/// neck, and a ring ripples out where it lands.
class _SwimmingButton extends StatefulWidget {
  const _SwimmingButton({
    required this.index,
    required this.slotWidth,
    required this.size,
    required this.top,
  });

  final int index;
  final double slotWidth;
  final double size;
  final double top;

  @override
  State<_SwimmingButton> createState() => _SwimmingButtonState();
}

class _SwimmingButtonState extends State<_SwimmingButton>
    with SingleTickerProviderStateMixin {
  static const Curve _headCurve = Cubic(0.3, 1.15, 0.45, 1);
  static const Curve _tailCurve = Curves.easeInOutCubic;

  late final AnimationController _swim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );

  /// Where the drop and its tail were when the last swim started, in tabs.
  late double _fromHead = widget.index.toDouble();
  late double _fromTail = widget.index.toDouble();
  late int _target = widget.index;

  @override
  void didUpdateWidget(_SwimmingButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == _target) return;
    final head = _position(_fromHead, _headCurve);
    final tail = _position(_fromTail, _tailCurve);
    _fromHead = head;
    _fromTail = tail;
    _target = widget.index;
    if (MediaQuery.disableAnimationsOf(context)) {
      _swim.value = 1;
    } else {
      _swim.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _swim.dispose();
    super.dispose();
  }

  double _position(double from, Curve curve) =>
      from + (_target - from) * curve.transform(_swim.value);

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _swim,
      builder: (context, _) => CustomPaint(
        painter: _LiquidPainter(
          head: (_position(_fromHead, _headCurve) + 0.5) * widget.slotWidth,
          tail: (_position(_fromTail, _tailCurve) + 0.5) * widget.slotWidth,
          progress: _swim.value,
          radius: widget.size / 2,
          centerY: widget.top + widget.size / 2,
          color: dkBg(const Color(0xFF1E5BFF)),
          glow: dkAccent(const Color(0x661E5BFF)),
        ),
      ),
    );
  }
}

class _LiquidPainter extends CustomPainter {
  const _LiquidPainter({
    required this.head,
    required this.tail,
    required this.progress,
    required this.radius,
    required this.centerY,
    required this.color,
    required this.glow,
  });

  final double head;
  final double tail;
  final double progress;
  final double radius;
  final double centerY;
  final Color color;
  final Color glow;

  @override
  void paint(Canvas canvas, Size size) {
    // 0 at both ends of the swim, 1 halfway.
    final flight = sin(progress * pi);
    final headRadius = radius * (1 - 0.1 * flight);
    final tailRadius = radius * (1 - 0.55 * flight);
    final headCenter = Offset(head, centerY);
    final tailCenter = Offset(tail, centerY);

    var shape = Path()
      ..addOval(Rect.fromCircle(center: headCenter, radius: headRadius));
    if ((head - tail).abs() > 1) {
      // The longer the drop is stretched, the thinner its neck.
      final stretch = ((head - tail).abs() / (radius * 7)).clamp(0.0, 1.0);
      final waist = min(headRadius, tailRadius) * (1 - 0.75 * stretch);
      final middle = (head + tail) / 2;
      final neck = Path()
        ..moveTo(tail, centerY - tailRadius)
        ..quadraticBezierTo(middle, centerY - waist, head, centerY - headRadius)
        ..lineTo(head, centerY + headRadius)
        ..quadraticBezierTo(middle, centerY + waist, tail, centerY + tailRadius)
        ..close();
      shape = Path.combine(PathOperation.union, shape, neck);
      shape = Path.combine(
        PathOperation.union,
        shape,
        Path()
          ..addOval(Rect.fromCircle(center: tailCenter, radius: tailRadius)),
      );
    }

    canvas.drawPath(
      shape.shift(const Offset(0, 3)),
      Paint()
        ..color = glow
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
    );
    canvas.drawPath(shape, Paint()..color = color);

    final ripple = ((progress - 0.55) / 0.45).clamp(0.0, 1.0);
    if (ripple > 0 && ripple < 1) {
      canvas.drawCircle(
        headCenter,
        radius + 9 * Curves.easeOut.transform(ripple),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * (1 - ripple) + 0.5
          ..color = color.withValues(alpha: 0.55 * (1 - ripple)),
      );
    }
  }

  @override
  bool shouldRepaint(_LiquidPainter old) =>
      old.head != head ||
      old.tail != tail ||
      old.progress != progress ||
      old.radius != radius ||
      old.centerY != centerY ||
      old.color != color ||
      old.glow != glow;
}

class _AppNavButton extends StatelessWidget {
  final AppNavItem item;
  final bool selected;
  final double panelHeight;
  final double iconAreaHeight;
  final double labelGap;
  final double iconSize;
  final VoidCallback onTap;

  const _AppNavButton({
    required this.item,
    required this.selected,
    required this.panelHeight,
    required this.iconAreaHeight,
    required this.labelGap,
    required this.iconSize,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final iconColor = selected ? Colors.white : const Color(0xFF6F86B5);
    final labelColor = selected
        ? const Color(0xFF1E5BFF)
        : const Color(0xFF6F86B5);

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: Tooltip(
        message: item.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: SizedBox(
              height: panelHeight,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: iconAreaHeight,
                      child: Center(
                        child: AnimatedScale(
                          scale: selected ? 1.12 : 1,
                          duration: const Duration(milliseconds: 460),
                          curve: Curves.easeOutBack,
                          child: TweenAnimationBuilder<Color?>(
                          tween: ColorTween(end: iconColor),
                          duration: const Duration(milliseconds: 160),
                          builder: (context, animatedColor, _) => Icon(
                            selected ? (item.selectedIcon ?? item.icon) : item.icon,
                            size: iconSize,
                            color: dkFgN(animatedColor),
                          ),
                        ),
                        ),
                      ),
                    ),
                    SizedBox(height: labelGap),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: TweenAnimationBuilder<Color?>(
                        tween: ColorTween(end: labelColor),
                        duration: const Duration(milliseconds: 160),
                        builder: (context, animatedColor, _) => Text(
                          item.label,
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: dkFgN(animatedColor),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

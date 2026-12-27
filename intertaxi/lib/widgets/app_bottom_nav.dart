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
            boxShadow: const [
              BoxShadow(
                color: Color(0x403B82F6),
                blurRadius: 18,
                offset: Offset(0, 0),
              ),
              BoxShadow(
                color: Color(0x1F3B82F6),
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

/// The round button behind the selected icon. It swims to the next tab: its
/// front edge runs ahead, the back edge catches up, and it bobs on the way.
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
  late final AnimationController _swim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 460),
    value: 1,
  );

  /// The button's edges when the last swim started, counted in tabs.
  late double _fromLeft = widget.index.toDouble();
  late double _fromRight = widget.index.toDouble();
  late int _target = widget.index;

  @override
  void didUpdateWidget(_SwimmingButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index == _target) return;
    final edges = _edges();
    _fromLeft = edges.left;
    _fromRight = edges.right;
    _target = widget.index;
    _swim.forward(from: 0);
  }

  @override
  void dispose() {
    _swim.dispose();
    super.dispose();
  }

  ({double left, double right}) _edges() {
    final front = Curves.easeOutCubic.transform(_swim.value);
    final back = Curves.easeInOutCubic.transform(_swim.value);
    final movingRight = _target > _fromLeft;
    return (
      left: _fromLeft + (_target - _fromLeft) * (movingRight ? back : front),
      right: _fromRight + (_target - _fromRight) * (movingRight ? front : back),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _swim,
      builder: (context, _) {
        final t = _swim.value;
        final edges = _edges();
        final stretch = (edges.right - edges.left) * widget.slotWidth;
        // A stretched button gets thinner, like a swimmer.
        final squeeze = min(12.0, stretch / widget.slotWidth * 14);
        final bob = sin(t * pi * 3) * 5 * (1 - t);
        final start =
            edges.left * widget.slotWidth +
            (widget.slotWidth - widget.size) / 2;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // Two drops trail behind while it swims.
            if (t < 1)
              for (final (distance, radius) in const [(10.0, 4.0), (20.0, 2.5)])
                Positioned(
                  left: _target > _fromLeft
                      ? start - distance
                      : start + widget.size + stretch + distance - radius * 2,
                  top: widget.top + widget.size / 2 - radius - bob,
                  width: radius * 2,
                  height: radius * 2,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: dkBg(
                        const Color(0xFF1E5BFF),
                      ).withValues(alpha: 0.45 * (1 - t)),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            Positioned(
              left: start,
              top: widget.top + squeeze / 2 + bob,
              width: widget.size + stretch,
              height: widget.size - squeeze,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: dkBg(const Color(0xFF1E5BFF)),
                  borderRadius: BorderRadius.circular(widget.size),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x661E5BFF),
                      blurRadius: 14,
                      offset: Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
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

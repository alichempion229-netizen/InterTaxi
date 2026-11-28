import 'package:flutter/material.dart';

class AnimatedTabBody extends StatefulWidget {
  const AnimatedTabBody({
    super.key,
    required this.index,
    required this.children,
    this.duration = const Duration(milliseconds: 280),
  });

  final int index;
  final List<Widget> children;
  final Duration duration;

  @override
  State<AnimatedTabBody> createState() => _AnimatedTabBodyState();
}

class _AnimatedTabBodyState extends State<AnimatedTabBody>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.duration,
    value: 1,
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  );
  int _direction = 1;
  bool _reduceMotion = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion) {
      _controller.stop();
      _controller.value = 1;
    }
  }

  @override
  void didUpdateWidget(covariant AnimatedTabBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.duration != widget.duration) {
      _controller.duration = widget.duration;
    }
    if (oldWidget.index == widget.index) return;
    _direction = widget.index > oldWidget.index ? 1 : -1;
    if (_reduceMotion) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: IndexedStack(
      index: widget.index,
      children: [
        for (var index = 0; index < widget.children.length; index++)
          SlideTransition(
            position: index == widget.index
                ? Tween<Offset>(
                    begin: Offset(_direction * 0.08, 0),
                    end: Offset.zero,
                  ).animate(_progress)
                : const AlwaysStoppedAnimation<Offset>(Offset.zero),
            child: FadeTransition(
              opacity: index == widget.index
                  ? Tween<double>(begin: 0.88, end: 1).animate(_progress)
                  : const AlwaysStoppedAnimation<double>(1),
              child: RepaintBoundary(
                key: ValueKey('tab-$index'),
                child: widget.children[index],
              ),
            ),
          ),
      ],
    ),
  );
}

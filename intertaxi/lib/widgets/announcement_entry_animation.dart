import 'dart:async';

import 'package:flutter/material.dart';

/// Fades and lifts an announcement card into view, with a short list stagger.
class AnnouncementEntryAnimation extends StatefulWidget {
  const AnnouncementEntryAnimation({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  @override
  State<AnnouncementEntryAnimation> createState() =>
      _AnnouncementEntryAnimationState();
}

class _AnnouncementEntryAnimationState
    extends State<AnnouncementEntryAnimation>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 360),
  );
  Timer? _staggerTimer;

  @override
  void initState() {
    super.initState();
    _startEntry();
  }

  void _startEntry() {
    final delay = Duration(
      milliseconds: (widget.index * 55).clamp(0, 275).toInt(),
    );
    _staggerTimer = Timer(delay, () {
      if (mounted) _controller.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _staggerTimer?.cancel();
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _staggerTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final progress = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    return FadeTransition(
      opacity: Tween<double>(begin: 0, end: 1).animate(progress),
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.08),
          end: Offset.zero,
        ).animate(progress),
        child: widget.child,
      ),
    );
  }
}

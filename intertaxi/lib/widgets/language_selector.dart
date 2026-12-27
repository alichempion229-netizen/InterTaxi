import 'dart:math';
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intertaxi/theme/app_theme.dart';

import '../l10n/app_localizations.dart';

/// Tab panel for choosing the app language, used by both settings screens.
///
/// It looks like the bottom navigation panel. The blue pill swims to the chosen
/// language: its front edge runs ahead and the back edge catches up.
class LanguageSelector extends StatefulWidget {
  const LanguageSelector({super.key});

  @override
  State<LanguageSelector> createState() => _LanguageSelectorState();
}

class _LanguageSelectorState extends State<LanguageSelector>
    with SingleTickerProviderStateMixin {
  // Each language is named in itself, so these are not translated.
  static const List<({String code, String short, String name})> _languages = [
    (code: 'tg', short: 'TJ', name: 'Тоҷикӣ'),
    (code: 'ru', short: 'RU', name: 'Русский'),
    (code: 'en', short: 'EN', name: 'English'),
  ];

  static const double _height = 74;
  static const double _inset = 6;

  late final AnimationController _swim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
    value: 1,
  );

  /// The pill's edges when the last swim started, counted in tabs.
  late double _fromLeft = _selected.toDouble();
  late double _fromRight = _selected + 1;
  late int _target = _selected;

  int get _selected => _languages.indexWhere(
    (language) => language.code == AppLocalizations.language.value,
  );

  @override
  void initState() {
    super.initState();
    AppLocalizations.language.addListener(_startSwim);
  }

  @override
  void dispose() {
    AppLocalizations.language.removeListener(_startSwim);
    _swim.dispose();
    super.dispose();
  }

  void _startSwim() {
    final edges = _edges();
    _fromLeft = edges.left;
    _fromRight = edges.right;
    _target = _selected;
    _swim.forward(from: 0);
  }

  ({double left, double right}) _edges() {
    final t = _swim.value;
    final front = Curves.easeOutCubic.transform(t);
    final back = Curves.easeInOutCubic.transform(t);
    final movingRight = _target > _fromLeft;
    return (
      left: lerpDouble(_fromLeft, _target, movingRight ? back : front)!,
      right: lerpDouble(_fromRight, _target + 1, movingRight ? front : back)!,
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selected;
    return Container(
      height: _height,
      padding: const EdgeInsets.all(_inset),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            dkCard(const Color(0xFFFFFFFF)),
            dkCard(const Color(0xFFEAF3FF)),
          ],
        ),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: dkLine(const Color(0xFF3B82F6)), width: 1.2),
        boxShadow: const [
          BoxShadow(color: Color(0x333B82F6), blurRadius: 18),
          BoxShadow(
            color: Color(0x1F3B82F6),
            blurRadius: 30,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabWidth = constraints.maxWidth / _languages.length;
          return Stack(
            fit: StackFit.expand,
            children: [
              AnimatedBuilder(
                animation: _swim,
                builder: (context, _) {
                  final edges = _edges();
                  final width = (edges.right - edges.left) * tabWidth;
                  // A stretched pill gets thinner, and it bobs like a swimmer.
                  final squeeze = min(
                    8.0,
                    max(0.0, width - tabWidth) / tabWidth * 9,
                  );
                  final bob = sin(_swim.value * pi * 3) * 3 * (1 - _swim.value);
                  return Stack(
                    children: [
                      Positioned(
                        left: edges.left * tabWidth,
                        width: width,
                        top: squeeze / 2 + bob,
                        bottom: squeeze / 2 - bob,
                        child: _Pill(progress: _swim.value),
                      ),
                    ],
                  );
                },
              ),
              Row(
                children: [
                  for (var i = 0; i < _languages.length; i++)
                    Expanded(
                      child: _LanguageTab(
                        short: _languages[i].short,
                        name: _languages[i].name,
                        selected: i == selected,
                        onTap: () {
                          HapticFeedback.selectionClick();
                          AppLocalizations.setLanguage(_languages[i].code);
                        },
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}

/// The blue pill, with two air bubbles that rise while it swims.
class _Pill extends StatelessWidget {
  const _Pill({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: dkPrimaryGradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x661E5BFF),
            blurRadius: 14,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: CustomPaint(painter: _BubblePainter(progress)),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter(this.progress);

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    if (progress >= 1) return;
    final paint = Paint()
      ..color = Colors.white.withValues(alpha: 0.55 * (1 - progress));
    for (final (x, start, radius) in const [
      (0.18, 0.80, 3.0),
      (0.84, 0.70, 2.0),
      (0.72, 0.90, 1.5),
    ]) {
      canvas.drawCircle(
        Offset(size.width * x, size.height * (start - progress * 0.6)),
        radius,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) =>
      oldDelegate.progress != progress;
}

class _LanguageTab extends StatelessWidget {
  const _LanguageTab({
    required this.short,
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String short;
  final String name;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? dkOn(Colors.white)
        : dkFg(const Color(0xFF6F86B5));
    return Semantics(
      button: true,
      selected: selected,
      label: name,
      excludeSemantics: true,
      onTap: onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Center(
          child: AnimatedScale(
            scale: selected ? 1.06 : 1,
            duration: const Duration(milliseconds: 420),
            curve: Curves.easeOutBack,
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 260),
              style: DefaultTextStyle.of(context).style.copyWith(color: color),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        short,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      Text(
                        name,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

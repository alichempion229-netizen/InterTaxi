import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Splits the top edge of a picture into the stretches that snow can rest on.
///
/// [tops] holds, for every pixel column, the height of its highest ink, or null
/// where nothing is high enough to catch snow. A stretch ends at an empty column
/// or a step steeper than [maxStep]; stretches narrower than [minWidth] are
/// dropped. Each point is (column, height).
List<List<Offset>> snowLedges(
  List<double?> tops, {
  double maxStep = 3,
  int minWidth = 3,
}) {
  final ledges = <List<Offset>>[];
  var ledge = <Offset>[];
  void close() {
    if (ledge.length >= minWidth) ledges.add(ledge);
    ledge = <Offset>[];
  }

  for (var x = 0; x < tops.length; x++) {
    final top = tops[x];
    if (top == null) {
      close();
      continue;
    }
    if (ledge.isNotEmpty && (top - ledge.last.dy).abs() > maxStep) close();
    ledge.add(Offset(x.toDouble(), top));
  }
  close();
  return ledges;
}

/// [text] with snow lying on the tops of its letters.
///
/// The letters are drawn once off screen to find their real outline, so the
/// snow sits right on them whatever font the phone uses.
class SnowCappedText extends StatefulWidget {
  const SnowCappedText({super.key, required this.text});

  final TextSpan text;

  @override
  State<SnowCappedText> createState() => _SnowCappedTextState();
}

class _SnowCappedTextState extends State<SnowCappedText> {
  List<List<Offset>> _ledges = const [];
  String? _measured;

  @override
  void initState() {
    super.initState();
    _measure();
  }

  @override
  void didUpdateWidget(SnowCappedText oldWidget) {
    super.didUpdateWidget(oldWidget);
    _measure();
  }

  Future<void> _measure() async {
    final size = widget.text.style?.fontSize ?? 14;
    final key = '${widget.text.toPlainText()}@$size';
    if (key == _measured) return;
    _measured = key;

    final painter = TextPainter(
      text: widget.text,
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width.ceil();
    final height = painter.height.ceil();
    // Lower than this is the inside of a letter, not its top.
    final lowest =
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic) -
        size * 0.42;
    final recorder = ui.PictureRecorder();
    painter.paint(Canvas(recorder), Offset.zero);
    painter.dispose();
    if (width <= 0 || height <= 0) return;

    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final pixels = await image.toByteData();
    picture.dispose();
    image.dispose();
    if (pixels == null || !mounted || key != _measured) return;

    final tops = List<double?>.generate(width, (x) {
      for (var y = 0; y < height && y <= lowest; y++) {
        // Four bytes a pixel; the last one is how solid it is.
        if (pixels.getUint8((y * width + x) * 4 + 3) > 127) return y.toDouble();
      }
      return null;
    });
    setState(() => _ledges = snowLedges(tops));
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      foregroundPainter: _LedgeSnowPainter(
        _ledges,
        widget.text.style?.fontSize ?? 14,
      ),
      child: RichText(text: widget.text),
    );
  }
}

class _LedgeSnowPainter extends CustomPainter {
  const _LedgeSnowPainter(this.ledges, this.fontSize);

  final List<List<Offset>> ledges;
  final double fontSize;

  @override
  void paint(Canvas canvas, Size size) {
    final snow = Paint()..color = const Color(0xFFFFFFFF);
    // A blue rim keeps white snow visible on the light background.
    final rim = Paint()
      ..color = const Color(0xB37FA8E0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;

    for (final ledge in ledges) {
      final depth = min(fontSize * 0.11, ledge.length * 0.45);
      final path = Path();
      // The rounded upper side, left to right.
      for (var i = 0; i < ledge.length; i++) {
        final along = i / (ledge.length - 1);
        final heap = depth * sqrt(sin(pi * along).clamp(0, 1));
        final bump = 1 + 0.18 * sin(ledge[i].dx * 0.7);
        final point = Offset(ledge[i].dx, ledge[i].dy - heap * bump);
        i == 0 ? path.moveTo(point.dx, point.dy) : path.lineTo(point.dx, point.dy);
      }
      // Back along the letter, sinking in a little so nothing shows between.
      for (final point in ledge.reversed) {
        path.lineTo(point.dx, point.dy + 1.5);
      }
      path.close();
      canvas.drawPath(path, snow);
      canvas.drawPath(path, rim);
    }
  }

  @override
  bool shouldRepaint(_LedgeSnowPainter oldDelegate) =>
      oldDelegate.ledges != ledges || oldDelegate.fontSize != fontSize;
}

/// The red New Year cap with white fur and a bobble, to sit on the logo.
class NewYearHat extends StatelessWidget {
  const NewYearHat({super.key, required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return CustomPaint(size: Size(width, width * 0.8), painter: _HatPainter());
  }
}

class _HatPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // The cloth: up from the brim, then flopping over to the left.
    final cloth = Path()
      ..moveTo(w * 0.18, h * 0.82)
      ..cubicTo(w * 0.24, h * 0.30, w * 0.50, h * 0.02, w * 0.70, h * 0.10)
      ..cubicTo(w * 0.52, h * 0.16, w * 0.20, h * 0.28, w * 0.10, h * 0.58)
      ..cubicTo(w * 0.04, h * 0.36, w * 0.30, h * 0.02, w * 0.62, h * 0.04)
      ..cubicTo(w * 0.82, h * 0.08, w * 0.90, h * 0.46, w * 0.92, h * 0.82)
      ..close();
    canvas.drawPath(
      cloth,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFFF4D4D), Color(0xFFC81E1E)],
        ).createShader(Offset.zero & size),
    );

    final fur = Paint()..color = const Color(0xFFFFFFFF);
    final rim = Paint()
      ..color = const Color(0x807FA8E0)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final brim = RRect.fromRectAndRadius(
      Rect.fromLTRB(w * 0.10, h * 0.72, w, h),
      Radius.circular(h * 0.14),
    );
    canvas.drawRRect(brim, fur);
    canvas.drawRRect(brim, rim);

    final bobble = Offset(w * 0.11, h * 0.60);
    canvas.drawCircle(bobble, w * 0.11, fur);
    canvas.drawCircle(bobble, w * 0.11, rim);
  }

  @override
  bool shouldRepaint(_HatPainter oldDelegate) => false;
}

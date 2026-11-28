import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Displays an image with a pure green background keyed to transparency.
class ChromaKeyImage extends StatefulWidget {
  const ChromaKeyImage({
    super.key,
    required this.assetPath,
    required this.width,
    required this.height,
  });

  final String assetPath;
  final double width;
  final double height;

  @override
  State<ChromaKeyImage> createState() => _ChromaKeyImageState();
}

class _ChromaKeyImageState extends State<ChromaKeyImage> {
  static final Future<ui.FragmentProgram> _program =
      ui.FragmentProgram.fromAsset('shaders/chroma_key.frag');

  ui.Image? _image;
  ui.FragmentShader? _shader;

  @override
  void initState() {
    super.initState();
    _loadImage();
  }

  Future<void> _loadImage() async {
    final data = await rootBundle.load(widget.assetPath);
    final Uint8List bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    final program = await _program;
    if (!mounted) {
      frame.image.dispose();
      return;
    }
    setState(() {
      _image = frame.image;
      _shader = program.fragmentShader();
    });
  }

  @override
  void didUpdateWidget(covariant ChromaKeyImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath) {
      _image?.dispose();
      _shader?.dispose();
      _image = null;
      _shader = null;
      _loadImage();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    _shader?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    final shader = _shader;
    if (image == null || shader == null) {
      return SizedBox(width: widget.width, height: widget.height);
    }
    return SizedBox(
      width: widget.width,
      height: widget.height,
      child: CustomPaint(painter: _ChromaKeyPainter(image, shader)),
    );
  }
}

class _ChromaKeyPainter extends CustomPainter {
  const _ChromaKeyPainter(this.image, this.shader);

  final ui.Image image;
  final ui.FragmentShader shader;

  @override
  void paint(Canvas canvas, Size size) {
    shader
      ..setFloat(0, size.width)
      ..setFloat(1, size.height)
      ..setImageSampler(0, image);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = shader
        ..filterQuality = FilterQuality.high,
    );
  }

  @override
  bool shouldRepaint(covariant _ChromaKeyPainter oldDelegate) =>
      oldDelegate.image != image || oldDelegate.shader != shader;
}

import 'package:flutter/material.dart';

import '../services/api_service.dart';

/// Another user's profile picture in a circle. Shows [fallback] when they have
/// none, or when it cannot be loaded.
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.url,
    required this.fallback,
    this.size = 40,
  });

  final String url;
  final Widget fallback;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return fallback;
    final pixels = (size * MediaQuery.devicePixelRatioOf(context)).round();
    return ClipOval(
      child: Image.network(
        ApiService.resolvePhotoUrl(url),
        width: size,
        height: size,
        fit: BoxFit.cover,
        cacheWidth: pixels,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

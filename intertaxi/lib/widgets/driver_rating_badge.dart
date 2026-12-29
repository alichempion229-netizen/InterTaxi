import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/light_glass_theme.dart';
import '../l10n/app_localizations.dart';

/// The driver's average stars, or a short note before the first review.
class DriverRatingBadge extends StatelessWidget {
  final double rating;
  final int count;

  /// Colour of the text, so the badge fits the card it sits on.
  final Color color;

  const DriverRatingBadge({
    super.key,
    required this.rating,
    required this.count,
    required this.color,
  });

  /// Reads `driver_rating` and `driver_rating_count` of a trip or a booking.
  DriverRatingBadge.fromMap(
    Map<String, dynamic> map, {
    super.key,
    required this.color,
  }) : rating = double.tryParse('${map['driver_rating']}') ?? 0,
       count = int.tryParse('${map['driver_rating_count']}') ?? 0;

  @override
  Widget build(BuildContext context) {
    final rated = count > 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          rated ? AppIcons.star : AppIcons.star_border,
          size: 15,
          color: LightGlassColors.warning,
        ),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            rated ? '${rating.toStringAsFixed(1)} ($count)' : tr('Ҳоло баҳо нест'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ),
      ],
    );
  }
}

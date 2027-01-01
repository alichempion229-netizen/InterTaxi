import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../utils/route_strings.dart';

/// The OpenStreetMap credit, in the thin strip under the bottom navigation
/// panel. The map licence requires it to stay readable. It follows
/// the theme like the map does, with no box around it.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.paddingOf(context).bottom + 1,
      child: IgnorePointer(
        child: Text(
          RouteStrings.osmAttribution,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 8,
            height: 1.3,
            color: dkFg(const Color(0x99000000)),
          ),
        ),
      ),
    );
  }
}

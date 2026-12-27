import 'package:flutter/material.dart';

import '../utils/route_strings.dart';

/// The OpenStreetMap credit, in the thin strip under the bottom navigation
/// panel. The map licence requires it to stay readable. The tiles are light in
/// both themes, so the text is dark in both, with no box around it.
class MapCredit extends StatelessWidget {
  const MapCredit({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: MediaQuery.paddingOf(context).bottom + 1,
      child: const IgnorePointer(
        child: Text(
          RouteStrings.osmAttribution,
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 8, height: 1.3, color: Color(0x99000000)),
        ),
      ),
    );
  }
}

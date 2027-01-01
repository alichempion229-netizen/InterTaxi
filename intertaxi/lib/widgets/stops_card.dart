import 'package:flutter/material.dart';

import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/theme/app_theme.dart';

import '../constants/app_colors.dart';
import '../utils/trip_part.dart';

/// Lets the driver choose the towns on the way where passengers may get in
/// or out, and shows what a seat costs from and to each of them.
class StopsCard extends StatelessWidget {
  const StopsCard({
    super.key,
    required this.from,
    required this.to,
    required this.price,
    required this.chosen,
    required this.onChanged,
  });

  final String from;
  final String to;
  final int price;
  final Set<String> chosen;
  final ValueChanged<Set<String>> onChanged;

  @override
  Widget build(BuildContext context) {
    final towns = townsBetween(from, to);
    if (towns.isEmpty) return const SizedBox.shrink();
    final stops = stopsFor(from, to, chosen);
    final muted = TextStyle(
      fontSize: 13,
      height: 1.4,
      color: dkFg(AppColors.textSecondary),
    );
    String fare(String start, String end, int startShare, int endShare) =>
        '${tr(start)} → ${tr(end)}: '
        '${tr('{price} сомонӣ', {'price': partPrice(price, startShare, endShare)})}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Material(
        key: const ValueKey('stops-card'),
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(28),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.alt_route_rounded, color: dkFg(const Color(0xFF1D4ED8))),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Text(
                      tr('Шаҳрҳои сари роҳ'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: dkFg(const Color(0xFF0B1B4D)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr('Шаҳрҳоеро интихоб кунед, ки аз онҳо мусофир мегиред'),
                style: muted,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final town in towns)
                    FilterChip(
                      key: ValueKey('stop-${town.name}'),
                      label: Text(tr(town.name)),
                      selected: chosen.contains(town.name),
                      onSelected:
                          chosen.contains(town.name) ||
                              stops.length < maxTripStops
                          ? (on) => onChanged(
                              on
                                  ? {...chosen, town.name}
                                  : ({...chosen}..remove(town.name)),
                            )
                          : null,
                      showCheckmark: true,
                      checkmarkColor: dkOn(Colors.white),
                      backgroundColor: dkBg(const Color(0xFFF1F5F9)),
                      selectedColor: dkBg(const Color(0xFF0A5CFF)),
                      side: BorderSide(color: dkEdge(const Color(0xFFE2E8F0))),
                      labelStyle: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: chosen.contains(town.name)
                            ? dkOn(Colors.white)
                            : dkFg(const Color(0xFF0B1B4D)),
                      ),
                    ),
                ],
              ),
              if (price > 0)
                for (final stop in stops) ...[
                  const SizedBox(height: 8),
                  Text(
                    '${fare(from, stop.name, 0, stop.share)}\n'
                    '${fare(stop.name, to, stop.share, 1000)}',
                    style: muted,
                  ),
                ],
            ],
          ),
        ),
      ),
    );
  }
}

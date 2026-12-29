import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

const _backSeats = ['back_left', 'back_middle', 'back_right'];
const _thirdSeats = ['third_1', 'third_2', 'third_3', 'third_4'];

/// The seat codes of a car with [seatTotal] passenger places, front first.
List<String> carSeatCodes(int seatTotal) => [
  'front',
  ..._backSeats,
  if (seatTotal > 4) ..._thirdSeats,
];

/// What the driver reads about the chosen places, or '' without a choice.
String seatNames(Object? seats) {
  if (seats is! List) return '';
  return seats
      .map(
        (code) => switch (code) {
          'front' => tr('Пеш'),
          'back_left' => tr('Қафо чап'),
          'back_middle' => tr('Қафо миёна'),
          'back_right' => tr('Қафо рост'),
          _ => tr('Қатори сеюм'),
        },
      )
      .join(', ');
}

/// A top view of the car where the passenger taps the places to book.
class SeatPicker extends StatelessWidget {
  final int seatTotal;
  final Set<String> taken;
  final Set<String> selected;

  /// The most places this passenger may still choose.
  final int maxSeats;
  final ValueChanged<Set<String>> onChanged;

  const SeatPicker({
    super.key,
    required this.seatTotal,
    required this.taken,
    required this.selected,
    required this.maxSeats,
    required this.onChanged,
  });

  void _toggle(String code) {
    final next = {...selected};
    if (next.remove(code)) {
      // One place stays chosen.
      if (next.isEmpty) return;
    } else {
      // At the limit the newest tap replaces the oldest choice.
      if (next.length >= maxSeats && next.isNotEmpty) next.remove(next.first);
      next.add(code);
    }
    HapticFeedback.selectionClick();
    onChanged(next);
  }

  Widget _seat(String code) {
    final isTaken = taken.contains(code);
    final isSelected = selected.contains(code);
    final enabled = !isTaken && maxSeats > 0;
    final background = isSelected
        ? dkBg(AppColors.primaryBlue)
        : isTaken
        ? dkBg(AppColors.gray300)
        : dkBg(AppColors.primaryBlue.withValues(alpha: 0.07));
    final foreground = isSelected
        ? dkOn(AppColors.white)
        : isTaken
        ? dkFg(AppColors.gray600)
        : dkFg(AppColors.primaryBlue);
    return Semantics(
      button: true,
      enabled: enabled,
      selected: isSelected,
      label: '${seatNames([code])}${isTaken ? ', ${tr('Банд')}' : ''}',
      child: Material(
        key: ValueKey('seat-$code'),
        color: background,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: enabled ? () => _toggle(code) : null,
          borderRadius: BorderRadius.circular(14),
          child: SizedBox(
            width: 52,
            height: 52,
            child: Icon(
              isTaken ? AppIcons.person_rounded : AppIcons.event_seat_rounded,
              size: 24,
              color: foreground,
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(String title, List<Widget> seats) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Row(
      children: [
        SizedBox(
          width: 52,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              title,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: dkFg(AppColors.textSecondary),
              ),
            ),
          ),
        ),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: 232,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: seats,
              ),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final driver = SizedBox(
      width: 52,
      height: 52,
      child: Icon(
        AppIcons.directions_car_rounded,
        size: 26,
        color: dkFg(AppColors.textTertiary),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: dkBg(AppColors.white),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: dkEdge(AppColors.primaryBlue.withValues(alpha: 0.14)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Ҷойи худро интихоб кунед'),
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: dkFg(AppColors.textPrimary),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            seatNames(selected.toList()),
            style: TextStyle(
              fontSize: 12,
              color: dkFg(AppColors.textTertiary),
            ),
          ),
          // The driver sits on the left, the front passenger on the right.
          _row(tr('Пеш'), [driver, const SizedBox(width: 52), _seat('front')]),
          _row(tr('Қафо'), [for (final code in _backSeats) _seat(code)]),
          if (seatTotal > 4)
            _row(tr('Қатори 3'), [for (final code in _thirdSeats) _seat(code)]),
        ],
      ),
    );
  }
}

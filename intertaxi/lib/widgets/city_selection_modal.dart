import 'package:intertaxi/theme/app_theme.dart';
import 'package:intertaxi/l10n/app_localizations.dart';
import 'package:intertaxi/app_icons.dart';
import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/app_constants.dart';
import '../services/recent_routes.dart';

export '../services/recent_routes.dart' show RecentRoute;

/// The supported Tajik cities / districts available for route selection.
///
/// IMPORTANT: keep this list identical to the driver's location list
/// (main.dart `_allLocations` and create_order_screen `_locations`) —
/// the passenger's search matches driver announcements by exact city
/// name, so any mismatch here silently hides driver trips.

const List<String> tajikCityNames = [
  'Душанбе', 'Хуҷанд', 'Бохтар', 'Кӯлоб', 'Хоруғ', 'Турсунзода',
  'Ваҳдат', 'Ҳисор', 'Панҷакент', 'Истаравшан', 'Исфара', 'Конибодом',
  'Гулистон', 'Бӯстон', 'Истиқлол', 'Норак', 'Левакант', 'Роғун',
];

const List<String> tajikDistrictNames = [
  'Айнӣ', 'Ашт', 'Бобоҷон Ғафуров', 'Деваштич', 'Зафаробод',
  'Кӯҳистони Мастчоҳ', 'Мастчоҳ', 'Спитамен', 'Шаҳристон',
  'Ҷаббор Расулов', 'Ванҷ', 'Дарвоз', 'Ишкошим', 'Мурғоб',
  'Роштқалъа', 'Рӯшон', 'Шуғнон', 'Балҷувон', 'Вахш', 'Восеъ',
  'Данғара', 'Дӯстӣ', 'Ҷайҳун', 'Ҷалолиддини Балхӣ',
  'Мир Сайид Алии Ҳамадонӣ', 'Носири Хусрав', 'Панҷ', 'Қубодиён',
  'Кӯшониён', 'Мӯъминобод', 'Темурмалик', 'Фархор', 'Ховалинг',
  'Хуросон', 'Шаҳритус', 'Шамсиддин Шоҳин', 'Ёвон',
  'Абдураҳмони Ҷомӣ', 'Варзоб', 'Лахш', 'Нуробод', 'Рашт', 'Рӯдакӣ',
  'Сангвор', 'Тоҷикобод', 'Файзобод', 'Шаҳринав',
];

const List<String> tajikCities = [...tajikCityNames, ...tajikDistrictNames];

/// Shows a Modal Bottom Sheet with the list of Tajik cities.
/// Resolves with the selected city name, or null when dismissed.
Future<String?> showCitySelectionSheet({
  required BuildContext context,
  required String title,
  List<String> cities = tajikCities,
  String? selectedCity,
  List<RecentRoute> recentRoutes = const [],
  ValueChanged<RecentRoute>? onRoutePicked,
}) {
  return showModalBottomSheet<String>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (_) => _CitySelectionSheet(
      title: title,
      cities: cities,
      selectedCity: selectedCity,
      recentRoutes: recentRoutes,
      onRoutePicked: onRoutePicked,
    ),
  );
}

/// Premium accent used across the city selection sheet.
const Color _kPrimaryAccent = Color(0xFF1E56EC);

class _CitySelectionSheet extends StatefulWidget {
  final String title;
  final List<String> cities;
  final String? selectedCity;

  final List<RecentRoute> recentRoutes;
  final ValueChanged<RecentRoute>? onRoutePicked;

  const _CitySelectionSheet({
    required this.title,
    required this.cities,
    this.selectedCity,
    required this.recentRoutes,
    this.onRoutePicked,
  });

  @override
  State<_CitySelectionSheet> createState() => _CitySelectionSheetState();
}

class _CitySelectionSheetState extends State<_CitySelectionSheet> {
  String _query = '';
  String _placeType = 'Ҳама';

  /// Cities filtered by the search query (case-insensitive).
  List<String> get _filteredCities {
    final query = _query.trim().toLowerCase();
    final places = switch (_placeType) {
      'Шаҳр' => widget.cities.where(tajikCityNames.contains).toList(),
      'Ноҳия' => widget.cities.where(tajikDistrictNames.contains).toList(),
      _ => widget.cities,
    };
    if (query.isEmpty) return places;
    return places
        .where(
          (city) =>
              city.toLowerCase().contains(query) ||
              tr(city).toLowerCase().contains(query),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      decoration: BoxDecoration(
        color: dkPopup(AppColors.white),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(24),
          topRight: Radius.circular(24),
        ),
      ),
      child: Padding(
        // Keep the sheet above the keyboard while typing in the search field.
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            // Drag handle pill
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.screenPadding,
              ),
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'Ҳама', label: Text(tr('Ҳама'))),
                  ButtonSegment(value: 'Шаҳр', label: Text(tr('Шаҳр'))),
                  ButtonSegment(value: 'Ноҳия', label: Text(tr('Ноҳия'))),
                ],
                selected: {_placeType},
                onSelectionChanged: (selection) =>
                    setState(() => _placeType = selection.first),
                showSelectedIcon: false,
                style: ButtonStyle(
                  backgroundColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.selected)
                        ? dkAccent(_kPrimaryAccent)
                        : dkBg(const Color(0xFFEAF1FF)),
                  ),
                  foregroundColor: WidgetStateProperty.resolveWith((states) =>
                    states.contains(WidgetState.selected)
                        ? dkOn(Colors.white)
                        : dkFg(const Color(0xFF2452B8)),
                  ),
                  side: WidgetStateProperty.all(
                    BorderSide(color: dkLine(Color(0xFFD5E2FF))),
                  ),
                  shape: WidgetStateProperty.all(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Header: accent bar + bold title + subtitle + close button
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.screenPadding,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 4,
                    height: 24,
                    margin: const EdgeInsets.only(top: 2),
                    decoration: BoxDecoration(
                      color: dkBg(_kPrimaryAccent),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: dkFg(AppColors.textPrimary),
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          tr('Шаҳр ё ноҳияро интихоб кунед'),
                          style: TextStyle(
                            fontSize: 13,
                            color: dkFg(AppColors.textSecondary),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Quick dismiss
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(AppIcons.close_rounded, size: 20),
                    color: dkFgN(Colors.grey[600]),
                    style: IconButton.styleFrom(
                      backgroundColor: dkBgN(Colors.grey[100]),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            // Real-time search / filter field
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppConstants.screenPadding,
              ),
              child: TextField(
                onChanged: (value) => setState(() => _query = value),
                cursorColor: dkFg(_kPrimaryAccent),
                decoration: InputDecoration(
                  hintText: tr('Ҷустуҷӯи шаҳр ё ноҳия...'),
                  hintStyle: TextStyle(
                    fontSize: 14,
                    color: dkFg(AppColors.textTertiary),
                  ),
                  prefixIcon: Icon(
                    AppIcons.search_rounded,
                    color: dkFg(_kPrimaryAccent),
                  ),
                  isDense: true,
                  filled: true,
                  fillColor: dkBgN(Colors.grey[50]),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 14,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: dkLine(Colors.grey[200]!)),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(color: dkLine(Colors.grey[200]!)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide(
                      color: dkLine(_kPrimaryAccent),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 280),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.035),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey('$_placeType-$_query'),
                  child: _buildCitiesList(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCitiesList(BuildContext context) {
    final filteredCities = _filteredCities;

    // Empty state when the search query matches nothing.
    if (filteredCities.isEmpty) {
      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(
          left: AppConstants.screenPadding,
          right: AppConstants.screenPadding,
          bottom: MediaQuery.of(context).padding.bottom + 16,
        ),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 32),
            child: Column(
              children: [
                Icon(
                  AppIcons.search_off_rounded,
                  size: 48,
                  color: dkFgN(Colors.grey[400]),
                ),
                const SizedBox(height: 12),
                Text(
                  tr('Шаҳр ёфт нашуд'),
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                    color: dkFgN(Colors.grey[600]),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    // Recent routes lead the untouched list; a search or a filter hides them.
    final routes = _query.trim().isEmpty && _placeType == 'Ҳама'
        ? widget.recentRoutes
        : const <RecentRoute>[];
    final header = routes.isEmpty ? 0 : 1;

    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.only(
        left: AppConstants.screenPadding,
        right: AppConstants.screenPadding,
        bottom: MediaQuery.of(context).padding.bottom + 16,
      ),
      itemCount: filteredCities.length + header,
      itemBuilder: (context, index) {
        if (index < header) return _buildRecentRoutes(context, routes);
        final city = filteredCities[index - header];
        return _CityEntrance(
          index: index,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _CityTile(
              city: city,
              isSelected: city == widget.selectedCity,
              onTap: () => Navigator.of(context).pop(city),
            ),
          ),
        );
      },
    );
  }

  Widget _buildRecentRoutes(BuildContext context, List<RecentRoute> routes) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Масирҳои охирин'),
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: dkFg(AppColors.textSecondary),
              ),
            ),
            const SizedBox(height: 8),
            for (final route in routes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: dkBg(_kPrimaryAccent.withValues(alpha: 0.07)),
                  borderRadius: BorderRadius.circular(16),
                  clipBehavior: Clip.antiAlias,
                  child: ListTile(
                    minTileHeight: 52,
                    horizontalTitleGap: 12,
                    leading: Icon(
                      AppIcons.history_rounded,
                      size: 20,
                      color: dkFg(_kPrimaryAccent),
                    ),
                    title: Text(
                      '${tr(route.from)} → ${tr(route.to)}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: dkFg(AppColors.textPrimary),
                      ),
                    ),
                    onTap: () {
                      Navigator.of(context).pop();
                      widget.onRoutePicked?.call(route);
                    },
                  ),
                ),
              ),
          ],
        ),
      );
}

/// Reveals each row with a short upward motion. Lower rows start first, so the
/// visible names appear to rise from the bottom of the list.
class _CityEntrance extends StatefulWidget {
  final int index;
  final Widget child;

  const _CityEntrance({required this.index, required this.child});

  @override
  State<_CityEntrance> createState() => _CityEntranceState();
}

class _CityEntranceState extends State<_CityEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _entry;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 650),
    );
    final reverseStagger = (6 - widget.index).clamp(0, 6);
    final start = (reverseStagger * 45 / 650).toDouble();
    _entry = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1, curve: Curves.easeOutCubic),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _entry,
    child: SlideTransition(
      position: Tween<Offset>(
        begin: const Offset(0, 0.45),
        end: Offset.zero,
      ).animate(_entry),
      child: widget.child,
    ),
  );
}

/// Premium city tile: elevated rounded card with a circular pin badge,
/// active selection state, ripple and slight scale press feedback.
class _CityTile extends StatefulWidget {
  final String city;
  final bool isSelected;
  final VoidCallback onTap;

  const _CityTile({
    required this.city,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_CityTile> createState() => _CityTileState();
}

class _CityTileState extends State<_CityTile> {
  double _scale = 1.0;

  @override
  Widget build(BuildContext context) {
    final isSelected = widget.isSelected;
    return AnimatedScale(
      scale: _scale,
      duration: const Duration(milliseconds: 120),
      curve: Curves.easeOut,
      child: Material(
        color: dkBg(Colors.white),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _scale = 0.97),
          onTapUp: (_) => setState(() => _scale = 1.0),
          onTapCancel: () => setState(() => _scale = 1.0),
          borderRadius: BorderRadius.circular(16),
          splashColor: _kPrimaryAccent.withValues(alpha: 0.08),
          highlightColor: _kPrimaryAccent.withValues(alpha: 0.05),
          child: Ink(
            decoration: BoxDecoration(
              color: dkBg(isSelected
                  ? _kPrimaryAccent.withValues(alpha: 0.08)
                  : Colors.white),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: dkLine(isSelected ? _kPrimaryAccent : Colors.grey[200]!),
                width: isSelected ? 1.5 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.04),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  // Vibrant circular pin badge
                  Container(
                    width: 36,
                    height: 36,
                    decoration: BoxDecoration(
                      color: dkBg(_kPrimaryAccent.withValues(alpha: 0.1)),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      AppIcons.location_on_rounded,
                      size: 18,
                      color: dkFg(_kPrimaryAccent),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr(widget.city),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: dkFg(isSelected ? _kPrimaryAccent : Colors.black87),
                      ),
                    ),
                  ),
                  if (isSelected)
                    Icon(
                      AppIcons.check_circle_rounded,
                      size: 20,
                      color: dkFg(_kPrimaryAccent),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

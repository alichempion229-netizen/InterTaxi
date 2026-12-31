import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../services/api_service.dart';
import '../theme/app_theme.dart';

/// The heart on a ride's page that keeps its driver as a favourite.
class FavoriteDriverButton extends StatefulWidget {
  final String tripId;

  /// Null when it cannot be known (signed out or offline), '' when the driver
  /// is not a favourite, otherwise the favourite's id.
  final Future<String?> Function(String tripId) find;
  final Future<String?> Function(String tripId) add;
  final Future<bool> Function(String id) remove;

  const FavoriteDriverButton({
    super.key,
    required this.tripId,
    this.find = ApiService.findFavoriteDriver,
    this.add = ApiService.addFavoriteDriver,
    this.remove = ApiService.removeFavoriteDriver,
  });

  @override
  State<FavoriteDriverButton> createState() => _FavoriteDriverButtonState();
}

class _FavoriteDriverButtonState extends State<FavoriteDriverButton> {
  String? _id;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final id = await widget.find(widget.tripId);
    if (mounted) setState(() => _id = id);
  }

  Future<void> _toggle() async {
    final id = _id;
    if (id == null || _busy) return;
    setState(() => _busy = true);
    final adding = id.isEmpty;
    final added = adding ? await widget.add(widget.tripId) : null;
    final done = adding ? added != null : await widget.remove(id);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (done) _id = added ?? '';
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !done
              ? tr('Хатогӣ рӯй дод')
              : adding
              ? tr('Ба ронандаҳои дӯстдошта илова шуд')
              : tr('Аз ронандаҳои дӯстдошта хориҷ шуд'),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    if (id == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: tr('Ронандаи дӯстдошта'),
      onPressed: _busy ? null : _toggle,
      icon: Icon(
        id.isEmpty
            ? Icons.favorite_border_rounded
            : AppIcons.favorite_rounded,
        color: dkFg(id.isEmpty ? AppColors.textSecondary : Colors.redAccent),
      ),
    );
  }
}

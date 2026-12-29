import 'package:flutter/material.dart';

import '../app_icons.dart';
import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../services/phone_dialer.dart';
import '../theme/app_theme.dart';

const _red = Color(0xFFD64545);

/// A quiet SOS button. It only opens the choice; nothing is called until the
/// person picks a service and presses call in the phone's own dialler.
class SosButton extends StatelessWidget {
  /// A round button for the map screens instead of the labelled pill.
  final bool compact;

  const SosButton({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
      padding: WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: compact ? 0 : 14),
      ),
      backgroundColor: WidgetStatePropertyAll(dkPopup(AppColors.white)),
      foregroundColor: WidgetStatePropertyAll(dkFg(_red)),
      side: WidgetStatePropertyAll(
        BorderSide(color: dkLine(_red.withValues(alpha: 0.45))),
      ),
      shape: const WidgetStatePropertyAll(StadiumBorder()),
    );
    return Semantics(
      label: tr('Ёрии фаврӣ'),
      child: OutlinedButton(
        onPressed: () => showSosSheet(context),
        style: style,
        child: const Text(
          'SOS',
          style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
        ),
      ),
    );
  }
}

Future<void> showSosSheet(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  backgroundColor: dkPopup(AppColors.white),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (sheetContext) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr('Ёрии фаврӣ'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 19,
              fontWeight: FontWeight.w800,
              color: dkFg(AppColors.textPrimary),
            ),
          ),
          const SizedBox(height: 14),
          for (final (number, title) in [
            ('112', tr('Хадамоти наҷот')),
            ('102', tr('Милиса')),
            ('103', tr('Ёрии таъҷилӣ')),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: dkBg(_red.withValues(alpha: 0.07)),
                borderRadius: BorderRadius.circular(18),
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  leading: Icon(AppIcons.phone_rounded, color: dkFg(_red)),
                  title: Text(
                    title,
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      color: dkFg(AppColors.textPrimary),
                    ),
                  ),
                  trailing: Text(
                    number,
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: dkFg(_red),
                    ),
                  ),
                  onTap: () async {
                    final messenger = ScaffoldMessenger.of(context);
                    Navigator.pop(sheetContext);
                    if (await PhoneDialer.open(number)) return;
                    messenger.showSnackBar(
                      SnackBar(content: Text(tr('Барномаи занг кушода нашуд'))),
                    );
                  },
                ),
              ),
            ),
          TextButton(
            onPressed: () => Navigator.pop(sheetContext),
            child: Text(tr('Бекор кардан')),
          ),
        ],
      ),
    ),
  ),
);

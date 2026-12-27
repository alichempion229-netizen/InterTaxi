import 'package:flutter/material.dart';
import 'package:intertaxi/app_icons.dart';
import 'package:intertaxi/theme/app_theme.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../services/account_deletion.dart';

/// The settings row that deletes the account after a confirmation.
class DeleteAccountTile extends StatelessWidget {
  const DeleteAccountTile({
    super.key,
    this.deleteAccount = AccountDeletion.run,
  });

  final Future<String?> Function() deleteAccount;

  Future<void> _delete(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Ҳисобро нест мекунед?')),
        content: Text(
          tr(
            'Профил, аксҳо, ҳуҷҷатҳо, сафарҳо, бронҳо ва таърихи даромади шумо барои ҳамеша нест мешаванд. Онҳоро барқарор кардан мумкин нест.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(tr('Бекор кардан')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              tr('Нест кардан'),
              style: TextStyle(color: dkFg(AppColors.error)),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;

    final navigator = Navigator.of(context, rootNavigator: true);
    final progress = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          content: Row(
            children: [
              const CircularProgressIndicator(),
              const SizedBox(width: 20),
              Expanded(child: Text(tr('Ҳисоб нест мешавад…'))),
            ],
          ),
        ),
      ),
    );
    navigator.push(progress);
    String? error;
    try {
      error = await deleteAccount();
    } catch (exception) {
      debugPrint('Account deletion failed: $exception');
      error = tr('Хатогӣ рӯй дод');
    }
    if (progress.isActive) navigator.removeRoute(progress);
    if (error == null) {
      AccountDeletion.onDeleted?.call();
      return;
    }
    if (!context.mounted) return;
    final message = error;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Ҳисоб нест нашуд')),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(tr('Пӯшидан')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: () => _delete(context),
      leading: Icon(
        AppIcons.delete_outline_rounded,
        color: dkFg(AppColors.error),
      ),
      title: Text(
        tr('Нест кардани ҳисоб'),
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          color: dkFg(AppColors.error),
        ),
      ),
    );
  }
}

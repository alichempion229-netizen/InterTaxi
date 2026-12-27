import 'package:flutter/material.dart';
import 'package:intertaxi/theme/app_theme.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../services/api_service.dart';
import '../services/web_page.dart';

/// The settings row that opens the privacy policy.
class PrivacyPolicyTile extends StatelessWidget {
  const PrivacyPolicyTile({super.key});

  Future<void> _open(BuildContext context) async {
    final address = Uri.parse('${await ApiService.resolveBaseUrl()}/privacy');
    if (await WebPage.open(address) || !context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(tr('Сиёсати махфият')),
        content: SelectableText('$address'),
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
      onTap: () => _open(context),
      leading: Icon(LucideIcons.shieldCheck, color: dkFg(AppColors.primaryBlue)),
      title: Text(
        tr('Сиёсати махфият'),
        style: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: dkFg(AppColors.textPrimary),
        ),
      ),
    );
  }
}

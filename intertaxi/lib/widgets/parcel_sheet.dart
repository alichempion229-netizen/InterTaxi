import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../l10n/app_localizations.dart';
import '../theme/app_theme.dart';

/// Asks what to send and to whom. Returns null when closed.
Future<Map<String, Object>?> showParcelSheet(
  BuildContext context, {
  required int price,
}) => showModalBottomSheet<Map<String, Object>>(
  context: context,
  isScrollControlled: true,
  backgroundColor: dkPopup(AppColors.white),
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  ),
  builder: (context) => _ParcelForm(price: price),
);

class _ParcelForm extends StatefulWidget {
  final int price;

  const _ParcelForm({required this.price});

  @override
  State<_ParcelForm> createState() => _ParcelFormState();
}

class _ParcelFormState extends State<_ParcelForm> {
  final _form = GlobalKey<FormState>();
  final _description = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  bool _accepted = false;

  @override
  void dispose() {
    _description.dispose();
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    TextInputType? keyboard,
    int? maxLength,
    String? Function(String)? check,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: TextFormField(
      controller: controller,
      keyboardType: keyboard,
      maxLength: maxLength,
      decoration: InputDecoration(
        labelText: label,
        counterText: '',
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
      ),
      validator: (value) {
        final text = (value ?? '').trim();
        if (text.isEmpty) return tr('Ин майдонро пур кунед');
        return check?.call(text);
      },
    ),
  );

  void _send() {
    if (!_form.currentState!.validate() || !_accepted) return;
    Navigator.pop<Map<String, Object>>(context, {
      'description': _description.text.trim(),
      'receiver_name': _name.text.trim(),
      'receiver_phone': _phone.text.trim(),
      'accept_rules': true,
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        // Stays above the keyboard.
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          16 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Посылка фиристодан'),
                style: TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: dkFg(AppColors.textPrimary),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                tr('{price} сомонӣ', {'price': widget.price}),
                style: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: dkFg(AppColors.primaryBlue),
                ),
              ),
              const SizedBox(height: 14),
              _field(_description, tr('Дар дохил чӣ аст?'), maxLength: 200),
              _field(_name, tr('Номи қабулкунанда'), maxLength: 80),
              _field(
                _phone,
                tr('Телефони қабулкунанда'),
                keyboard: TextInputType.phone,
                maxLength: 20,
                check: (text) => text.replaceAll(RegExp(r'\D'), '').length < 9
                    ? tr('Рақам нодуруст аст')
                    : null,
              ),
              CheckboxListTile(
                value: _accepted,
                onChanged: (value) =>
                    setState(() => _accepted = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  tr(
                    'Дар посылка пул, силоҳ, маводи мухаддир ва дигар чизи манъшуда нест.',
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    color: dkFg(AppColors.textSecondary),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              FilledButton(
                onPressed: _accepted ? _send : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size(48, 52),
                  backgroundColor: dkBg(AppColors.primaryBlue),
                  foregroundColor: dkOn(AppColors.white),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: Text(tr('Фиристодан')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

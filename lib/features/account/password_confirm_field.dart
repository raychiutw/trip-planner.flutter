/// 確認框裡用來重新驗證身分的密碼欄（刪除帳號、登出其他裝置）。
library;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class PasswordConfirmField extends StatelessWidget {
  const PasswordConfirmField({
    required Key fieldKey,
    required this.controller,
    required this.enabled,
    required this.placeholder,
    required this.onSubmitted,
    this.onChanged,
    this.autofocus = false,
  }) : _fieldKey = fieldKey;

  final Key _fieldKey;
  final TextEditingController controller;
  final bool enabled;
  final String placeholder;
  final VoidCallback onSubmitted;
  final VoidCallback? onChanged;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CupertinoTextField(
      key: _fieldKey,
      controller: controller,
      enabled: enabled,
      autofocus: autofocus,
      obscureText: true,
      autocorrect: false,
      enableSuggestions: false,
      autofillHints: const [AutofillHints.password],
      placeholder: placeholder,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 13),
      placeholderStyle: TextStyle(color: scheme.onSurfaceVariant),
      style: TextStyle(color: scheme.onSurface),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      onChanged: onChanged == null ? null : (_) => onChanged!(),
      onSubmitted: (_) => onSubmitted(),
    );
  }
}

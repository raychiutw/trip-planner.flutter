/// 行程表單的「旅行幣別」一步內容（建立/編輯共用）：預設幣別、可以使用的幣別與本國幣別。
/// 匯率與合併結算不在這裡設定。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../models/expense_settings.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_button.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_picker_field.dart';

class TripCurrencySection extends StatelessWidget {
  const TripCurrencySection({
    super.key,
    required this.currencies,
    required this.value,
    required this.suggested,
    this.onChanged,
    this.enabled = true,
    this.notice,
    this.error,
    this.onConfirm,
  });

  final List<CurrencyOption> currencies;
  final CurrencyDraft value;
  final List<String> suggested;

  /// 為 null 時唯讀（viewer）。
  final ValueChanged<CurrencyDraft>? onChanged;
  final bool enabled;
  final String? notice;
  final String? error;

  /// 舊行程還沒設定幣別時的「確認幣別」。
  final VoidCallback? onConfirm;

  void _update(List<String> travel) => onChanged!(value.withTravel(travel));

  String? _name(String code) {
    for (final c in currencies) {
      if (c.code == code) return c.name;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = onChanged != null && enabled;
    final travel = value.travelCurrencies;
    final usable = [
      for (final code in travel)
        if (_name(code) == null) code,
      for (final c in currencies)
        if (c.code != value.homeCurrency) c.code,
    ];
    Widget message(String text, String key, Color color) => Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        0,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      child: Semantics(
        liveRegion: true,
        child: Text(
          text,
          key: ValueKey(key),
          style: theme.textTheme.bodyMedium?.copyWith(color: color),
        ),
      ),
    );
    return Column(
      key: const ValueKey('trip-currency-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (notice case final notice?)
          message(
            notice,
            'trip-currency-notice',
            theme.colorScheme.onSurfaceVariant,
          ),
        if (error case final error?)
          message(error, 'trip-currency-error', theme.colorScheme.error),
        if (onConfirm != null) ...[
          TpButton(
            key: const ValueKey('trip-currency-confirm'),
            label: '確認幣別',
            onPressed: enabled ? onConfirm : null,
          ),
          const SizedBox(height: TpSpacing.s5),
        ],
        TpFormSection(
          title: '預設幣別',
          footer: '記支出時會先帶入第一個幣別。',
          children: [
            if (travel.isEmpty) const TpFormRow(label: '未設定（用本國幣別記帳）'),
            for (final (index, code) in travel.indexed)
              TpFormRow(
                key: ValueKey('trip-currency-default-$code'),
                label: code,
                trailing: index == 0
                    ? Icon(
                        CupertinoIcons.checkmark_alt,
                        size: 20,
                        color: theme.colorScheme.primary,
                        semanticLabel: '目前的預設幣別',
                      )
                    : active
                    ? Semantics(
                        label: '$code，',
                        child: TpButton(
                          key: ValueKey('trip-currency-make-default-$code'),
                          label: '設為預設',
                          size: TpButtonSize.inline,
                          role: TpButtonRole.secondary,
                          onPressed: () => _update([
                            code,
                            for (final c in travel)
                              if (c != code) c,
                          ]),
                        ),
                      )
                    : null,
              ),
          ],
        ),
        TpFormSection(
          title: '可以使用的幣別',
          footer: '已經有支出用到的幣別不能移除。',
          children: [
            for (final code in usable)
              TpFormCheckRow(
                key: ValueKey('trip-currency-row-$code'),
                label: code,
                subtitle: [
                  ?_name(code),
                  if (suggested.contains(code)) '依國家建議',
                ].join('，'),
                checked: travel.contains(code),
                onChanged: active
                    ? (checked) => _update([
                        for (final c in travel)
                          if (c != code) c,
                        if (checked) code,
                      ])
                    : null,
              ),
          ],
        ),
        TpFormSection(
          title: '本國幣別',
          footer: '匯率與合併結算在「分帳 › 幣別與匯率」設定。',
          children: [
            TpPickerField<String>(
              key: const ValueKey('trip-currency-home'),
              label: '本國幣別',
              grouped: true,
              value: value.homeCurrency,
              options: {for (final c in currencies) c.code: c.label},
              onChanged: active
                  ? (code) => onChanged!(value.withHome(code))
                  : null,
            ),
          ],
        ),
      ],
    );
  }
}

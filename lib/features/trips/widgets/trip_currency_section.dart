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
import '../trip_currencies.dart';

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

  /// 已選與建議的排前面，其餘照原本順序。
  List<String> get _usable {
    final travel = value.travelCurrencies;
    final known = [
      for (final c in currencies)
        if (c.code != value.homeCurrency) c.code,
    ];
    bool first(String code) =>
        travel.contains(code) || suggested.contains(code);
    return [
      for (final code in travel)
        if (!known.contains(code)) code,
      ...known.where(first),
      ...known.where((code) => !first(code)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final active = onChanged != null && enabled;
    final travel = value.travelCurrencies;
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
            size: TpButtonSize.wide,
            role: TpButtonRole.secondary,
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
                label: currencyLabel(code, currencies),
                subtitle: suggested.contains(code) ? '依國家建議' : null,
                trailing: index == 0
                    ? Icon(
                        CupertinoIcons.checkmark_alt,
                        size: 20,
                        color: theme.colorScheme.primary,
                        semanticLabel: '目前的預設幣別',
                      )
                    : active
                    ? Semantics(
                        label: '${currencyLabel(code, currencies)}，',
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
          title: '本國幣別',
          footer: '沒有旅行幣別時用它記帳。',
          children: [
            TpPickerField<String>(
              key: const ValueKey('trip-currency-home'),
              label: '幣別',
              sheetTitle: '本國幣別',
              grouped: true,
              value: value.homeCurrency,
              options: {for (final c in currencies) c.code: c.label},
              onChanged: active
                  ? (code) => onChanged!(value.withHome(code))
                  : null,
            ),
          ],
        ),
        TpFormSection(
          title: '可以使用的幣別',
          footer: '勾選就生效。匯率與合併結算在分帳「⋯」選單的「幣別與匯率」設定。',
          children: [
            for (final code in _usable)
              TpFormCheckRow(
                key: ValueKey('trip-currency-row-$code'),
                label: currencyLabel(code, currencies),
                subtitle: suggested.contains(code) ? '依國家建議' : null,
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
      ],
    );
  }
}

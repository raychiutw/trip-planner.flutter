/// 行程表單的「幣別」段（建立/編輯共用）：旅行幣別清單平常只顯示，按「編輯」才能排序或移除；
/// 本國幣別用彈出式選擇。匯率與合併結算不在這裡設定。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../app/adaptive.dart';
import '../../../models/expense_settings.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_filled_button.dart';
import '../../../ui/tp_picker_field.dart';
import '../../../ui/tp_settings_group.dart';

class TripCurrencySection extends StatefulWidget {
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

  @override
  State<TripCurrencySection> createState() => _TripCurrencySectionState();
}

class _TripCurrencySectionState extends State<TripCurrencySection> {
  bool _editing = false;

  String _label(String code) {
    for (final c in widget.currencies) {
      if (c.code == code) return c.label;
    }
    return code;
  }

  void _update(List<String> travel) =>
      widget.onChanged?.call(widget.value.withTravel(travel));

  void _move(int from, int to) {
    final next = [...widget.value.travelCurrencies];
    next.insert(to, next.removeAt(from));
    _update(next);
  }

  Future<void> _add() async {
    final value = widget.value;
    final addable = [
      for (final c in widget.currencies)
        if (c.code != value.homeCurrency &&
            !value.travelCurrencies.contains(c.code))
          c,
    ];
    final picked = await showAppActionSheet<String>(
      context,
      title: '新增幣別',
      actions: [
        for (final c in addable) TpActionItem(value: c.code, label: c.label),
      ],
    );
    if (picked != null && mounted) {
      _update([...widget.value.travelCurrencies, picked]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final editable = widget.onChanged != null;
    final active = editable && widget.enabled;
    final travel = widget.value.travelCurrencies;
    final editing = _editing && active && travel.isNotEmpty;
    return Column(
      key: const ValueKey('trip-currency-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.notice != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              widget.notice!,
              key: const ValueKey('trip-currency-notice'),
              style: muted,
            ),
          ),
          const SizedBox(height: TpSpacing.s2),
        ],
        if (widget.error != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              widget.error!,
              key: const ValueKey('trip-currency-error'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
          ),
          const SizedBox(height: TpSpacing.s2),
        ],
        Row(
          children: [
            Expanded(child: Text('旅行幣別', style: theme.textTheme.titleSmall)),
            if (editable && travel.isNotEmpty)
              TextButton(
                key: const ValueKey('trip-currency-edit'),
                onPressed: active
                    ? () => setState(() => _editing = !_editing)
                    : null,
                child: Text(editing ? '完成' : '編輯'),
              ),
          ],
        ),
        TpGroupedSurface(
          children: [
            if (travel.isEmpty) const TpSettingsRow(title: '未設定（用本國幣別記帳）'),
            for (final (index, code) in travel.indexed)
              TpSettingsRow(
                key: ValueKey('trip-currency-row-$code'),
                title: _label(code),
                subtitle: widget.suggested.contains(code) ? '依國家建議' : null,
                value: !editing && index == 0 ? '預設' : null,
                trailing: editing
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: '上移：${_label(code)}',
                            onPressed: index == 0
                                ? null
                                : () => _move(index, index - 1),
                            icon: const Icon(CupertinoIcons.chevron_up),
                          ),
                          IconButton(
                            tooltip: '下移：${_label(code)}',
                            onPressed: index == travel.length - 1
                                ? null
                                : () => _move(index, index + 1),
                            icon: const Icon(CupertinoIcons.chevron_down),
                          ),
                          IconButton(
                            tooltip: '移除幣別：${_label(code)}',
                            onPressed: () => _update([
                              for (final c in travel)
                                if (c != code) c,
                            ]),
                            icon: const Icon(CupertinoIcons.minus_circle_fill),
                            color: theme.colorScheme.error,
                          ),
                        ],
                      )
                    : null,
              ),
            if (editable && !editing)
              TpSettingsRow(
                key: const ValueKey('trip-currency-add'),
                leading: Icon(
                  CupertinoIcons.plus_circle_fill,
                  color: active
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                title: '新增幣別',
                onTap: active ? _add : null,
              ),
          ],
        ),
        const SizedBox(height: TpSpacing.s1),
        Text('排第一的是記支出時的預設幣別；已經有支出用到的幣別不能移除。', style: muted),
        const SizedBox(height: TpSpacing.s3),
        TpPickerField<String>(
          key: const ValueKey('trip-currency-home'),
          label: '本國幣別',
          value: widget.value.homeCurrency,
          options: {for (final c in widget.currencies) c.code: c.label},
          onChanged: active
              ? (code) => widget.onChanged!(widget.value.withHome(code))
              : null,
        ),
        const SizedBox(height: TpSpacing.s1),
        Text('匯率與合併結算在「分帳 › 幣別與匯率」設定。', style: muted),
        if (widget.onConfirm != null) ...[
          const SizedBox(height: TpSpacing.s3),
          TpFilledButton(
            key: const ValueKey('trip-currency-confirm'),
            label: '確認幣別',
            onPressed: widget.enabled ? widget.onConfirm : null,
          ),
        ],
      ],
    );
  }
}

/// 「幣別與匯率」視窗：合併結算用的幣別與每種幣別的匯率；檢視成員只能看。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_form_page.dart';
import '../../models/expense_ledger.dart';
import '../../models/expense_settings.dart';
import '../../models/expense_settlement.dart';
import '../../theme/tokens.dart';
import '../../ui/dynamic_type.dart';
import '../../ui/tp_form.dart';
import '../trips/trip_currencies.dart';
import 'expense_providers.dart';
import 'expense_widgets.dart';
import 'ledger_form.dart';

/// 旅行幣別還沒確認時先到編輯行程，否則打開「幣別與匯率」視窗。
void openExpenseCurrencies(BuildContext context, ExpenseLedger ledger) {
  if (canWriteLedger(ledger) && !ledger.settings.confirmed) {
    unawaited(
      context.push<void>('/edit-trip/${Uri.encodeComponent(ledger.tripId)}'),
    );
    return;
  }
  unawaited(
    showAppTaskSheet<void>(
      context,
      builder: (_) => canWriteLedger(ledger)
          ? _RatesForm(settings: ledger.settings)
          : _RatesView(settings: ledger.settings),
    ),
  );
}

const _title = '幣別與匯率';

class _RatesView extends ConsumerWidget {
  const _RatesView({required this.settings});

  final ExpenseSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final options = ref.watch(expenseCurrencyOptionsProvider);
    final target = settings.settlementCurrency;
    return AppFormPage.viewer(
      title: _title,
      children: [
        const ExpenseCurrencyOptionsStatus(),
        if (target == null)
          const TpFormSection(children: [TpFormRow(label: '這趟行程還沒設定合併結算。')])
        else
          TpFormSection(
            children: [
              TpFormRow(label: '結算幣別', value: currencyLabel(target, options)),
              for (final MapEntry(:key, :value) in settings.rates.entries)
                if (key != target)
                  TpFormRow(
                    label: '1 ${currencyName(key, options)}',
                    value: '$value ${currencyName(target, options)}',
                  ),
            ],
          ),
      ],
    );
  }
}

class _RatesForm extends ConsumerStatefulWidget {
  const _RatesForm({required this.settings});

  final ExpenseSettings settings;

  @override
  ConsumerState<_RatesForm> createState() => _RatesFormState();
}

class _RatesFormState extends ConsumerState<_RatesForm> with LedgerFormState {
  late final _codes = {
    ...widget.settings.travelCurrencies,
    widget.settings.homeCurrency,
  };
  late final String _openedTarget =
      widget.settings.settlementCurrency ?? widget.settings.homeCurrency;
  late String _target = _openedTarget;
  late final Map<String, TextEditingController> _rates = {
    for (final code in _codes)
      code: TextEditingController(text: widget.settings.rates[code] ?? ''),
  };

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  bool get changed =>
      _target != _openedTarget ||
      _codes.any(
        (code) => _rates[code]!.text != (widget.settings.rates[code] ?? ''),
      );

  @override
  String errorReason(Object error) =>
      error is ApiError && error.code == 'STALE_ENTRY'
      ? '分帳設定已被其他人修改，請重新整理後再試。'
      : ledgerWriteErrorReason(error) ?? '請連線後再試。';

  bool get _invalid => _codes.any((code) {
    final text = _rates[code]!.text.trim();
    return code != _target && text.isNotEmpty && !rateValid(text);
  });

  Future<void> _submit() => save(() async {
    final settings = widget.settings;
    await ref
        .read(expenseRepositoryProvider)
        .updateSettings(
          settings.tripId,
          settlementRatesPatch(settings, _target, {
            ...settings.rates,
            for (final code in _codes) code: _rates[code]!.text,
          }),
        );
    ref.invalidate(expenseLedgerProvider(settings.tripId));
  });

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(expenseCurrencyOptionsProvider);
    final targetName = currencyName(_target, options);
    final large = isLargeTextScale(context);
    final invalid = _invalid;
    return AppFormPage(
      title: _title,
      action: AppFormAction(
        key: const ValueKey('settle-rates-save'),
        label: '儲存',
        busyLabel: '儲存中',
        onPressed: invalid ? null : () => unawaited(_submit()),
      ),
      hasChanges: hasChanges,
      busy: busy,
      error: formError,
      onRetry: retry(() => unawaited(_submit())),
      children: [
        const ExpenseCurrencyOptionsStatus(),
        TpFormSection(
          footer: '合併結算時，其他幣別會換算成這一種。旅行幣別在「編輯行程」修改。',
          children: [
            ExpensePopRow(
              title: '結算幣別',
              child: ExpensePopUpButton<String>(
                key: const ValueKey('settle-target-button'),
                tooltip: '結算幣別',
                value: _target,
                options: {
                  for (final code in {..._codes, _target})
                    code: currencyLabel(code, options),
                },
                onChanged: (code) => setState(() => _target = code),
              ),
            ),
          ],
        ),
        if (_codes.any((code) => code != _target))
          TpFormSection(
            title: '匯率',
            error: invalid ? '匯率要是大於 0 的數字，最多 8 位小數' : null,
            children: [
              for (final code in _codes)
                if (code != _target)
                  ExpensePopRow(
                    title: '1 ${currencyName(code, options)} =',
                    child: Row(
                      children: [
                        Expanded(
                          child: LedgerNumberField(
                            fieldKey: ValueKey('settle-rate-$code'),
                            controller: _rates[code]!,
                            label:
                                '1 ${currencyName(code, options)} 換多少$targetName',
                            hint: '匯率',
                            onChanged: (_) => setState(() {}),
                          ),
                        ),
                        if (!large)
                          Padding(
                            padding: const EdgeInsets.only(right: TpSpacing.s2),
                            child: Text(
                              targetName,
                              style: Theme.of(context).textTheme.bodyLarge
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ),
                      ],
                    ),
                  ),
            ],
          ),
      ],
    );
  }
}

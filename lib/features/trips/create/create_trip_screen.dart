/// 建立行程:目的地與名稱 → 國家與幣別 → 日期模式(固定/彈性)
/// → 每地天數(≥2 目的地)→ 更多需求(description)→ 送出。
library;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_feedback.dart';
import '../../../app/app_form_page.dart';
import '../../../app/my_trips.dart';
import '../../../models/trip_countries.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_chip.dart';
import '../../../ui/tp_compact_date_field.dart';
import '../../../ui/tp_compact_time_field.dart' show TpTimeFieldGroup;
import '../../../ui/tp_form.dart';
import '../../../ui/tp_segmented_control.dart';
import '../../offline/offline_sync.dart';
import '../trip_currencies.dart';
import '../widgets/destination_picker.dart';
import '../widgets/trip_country_section.dart';
import '../widgets/trip_currency_section.dart';
import 'create_trip_controller.dart';

class CreateTripScreen extends ConsumerStatefulWidget {
  const CreateTripScreen({super.key});

  @override
  ConsumerState<CreateTripScreen> createState() => _CreateTripScreenState();
}

class _CreateTripScreenState extends ConsumerState<CreateTripScreen> {
  final _name = TextEditingController();
  final _desc = TextEditingController();
  final _dates = TpTimeFieldGroup();

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _dates.dispose();
    super.dispose();
  }

  CreateTripController get _ctrl =>
      ref.read(createTripControllerProvider.notifier);

  Future<void> _submit() async {
    final controller = _ctrl;
    FocusManager.instance.primaryFocus?.unfocus();
    final saved = await controller.submit();
    if (saved != null && mounted && controller.canFinish(saved)) {
      HapticFeedback.lightImpact();
      ref.invalidate(myTripsProvider);
      context.go('/trips/${Uri.encodeComponent(saved.result.tripId)}');
      if (!saved.result.currenciesSaved) {
        showAppError(context, '行程已建立，但幣別沒有存到。請到「編輯行程」再設定一次。');
      }
    }
  }

  void _openDestinations() => pushAppFormStep<void>(
    context,
    (_) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(createTripControllerProvider);
        return DestinationPicker(
          enabled: _ctrl.editingEnabled,
          destinations: state.destinations,
          onAdd: _ctrl.addDestination,
          onRemove: _ctrl.removeDestination,
          onReorder: _ctrl.reorderDestination,
        );
      },
    ),
  );

  void _openCountries() => pushAppFormStep<void>(
    context,
    (_) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(createTripControllerProvider);
        return AppFormPage.step(
          title: '國家',
          children: [
            TripCountrySection(
              enabled: _ctrl.editingEnabled,
              selected: state.countries,
              suggested: state.suggestedCountries,
              hasDestinations: state.destinations.isNotEmpty,
              onAdd: _ctrl.addCountry,
              onRemove: _ctrl.removeCountry,
            ),
          ],
        );
      },
    ),
  );

  void _openCurrencies() => pushAppFormStep<void>(
    context,
    (_) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(createTripControllerProvider);
        final online = ref.watch(deviceOnlineProvider);
        return AppFormPage.step(
          title: '旅行幣別',
          children: [
            CurrencyOptionsBuilder(
              builder: (context, currencies) => TripCurrencySection(
                currencies: currencies,
                value: state.currencyDraft(currencies),
                suggested: state.suggestedCurrencies(currencies),
                enabled: _ctrl.editingEnabled && online,
                notice: online ? null : kCurrencyOfflineNotice,
                onChanged: _ctrl.setCurrencies,
              ),
            ),
          ],
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(createTripControllerProvider);
    final currencies = ref.watch(currencyOptionsProvider);
    ref.watch(recentDestinationsProvider);
    final enabled = _ctrl.editingEnabled;
    final hasPlace = state.destinations.isNotEmpty;

    return AppFormPage(
      title: '新增行程',
      action: AppFormAction(
        key: const ValueKey('create-submit'),
        label: '建立',
        busyLabel: _ctrl.isSaved ? '已建立，正在開啟行程' : '建立中',
        onPressed: _ctrl.canSubmit ? _submit : null,
      ),
      hasChanges: _ctrl.hasChanges,
      busy: !enabled,
      error: _ctrl.error,
      onRetry: _submit,
      children: [
        TpFormSection(
          children: [
            TpFormRow(
              key: const ValueKey('create-destinations'),
              label: '目的地',
              value: hasPlace
                  ? state.destinations.map((d) => d.name).join('、')
                  : '選擇',
              onTap: enabled ? _openDestinations : null,
            ),
            TpFormTextField(
              fieldKey: const ValueKey('create-name'),
              controller: _name,
              label: '行程名稱',
              hint: '行程名稱（可不填）',
              enabled: enabled,
              textInputAction: TextInputAction.done,
              onChanged: _ctrl.setName,
            ),
          ],
        ),
        if (hasPlace || state.countries.isNotEmpty)
          TpFormSection(
            footer: state.countries.isEmpty
                ? '抓不到目的地所在的國家，請挑一個，用來建議旅行幣別。'
                : null,
            children: [
              TpFormRow(
                key: const ValueKey('create-countries'),
                label: '國家',
                value: state.countries.isEmpty
                    ? '選擇'
                    : state.countries.map(countryName).join('、'),
                onTap: enabled ? _openCountries : null,
              ),
              TpFormRow(
                key: const ValueKey('create-currencies'),
                label: '旅行幣別',
                value: currencies.when(
                  data: (options) => travelCurrenciesLabel(
                    state.currencyDraft(options).travelCurrencies,
                  ),
                  loading: () => '載入中…',
                  error: (_, _) => '讀不到',
                ),
                onTap: enabled ? _openCurrencies : null,
              ),
            ],
          ),
        TpSegmentedControl<TripDateMode>(
          value: state.dateMode,
          options: const {
            TripDateMode.fixed: '固定日期',
            TripDateMode.flexible: '大概時間',
          },
          onChanged: enabled ? _ctrl.setDateMode : null,
        ),
        const SizedBox(height: TpSpacing.s4),
        if (state.dateMode == TripDateMode.fixed)
          _FixedDates(state: state, ctrl: _ctrl, group: _dates)
        else
          _FlexibleDate(state: state, ctrl: _ctrl),
        if (state.destinations.length >= 2)
          _DayQuotaSection(state: state, ctrl: _ctrl),
        TpFormSection(
          title: '更多需求',
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('create-desc'),
              controller: _desc,
              label: '更多需求',
              hint: '例如：想吃道地拉麵、逛二手書店（選填）',
              enabled: enabled,
              minLines: 3,
              maxLines: 6,
              maxLength: 2000,
              onChanged: _ctrl.setDescription,
            ),
          ],
        ),
      ],
    );
  }
}

String _ymd(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class _FixedDates extends StatelessWidget {
  const _FixedDates({
    required this.state,
    required this.ctrl,
    required this.group,
  });

  final CreateTripState state;
  final CreateTripController ctrl;
  final TpTimeFieldGroup group;

  @override
  Widget build(BuildContext context) {
    final today = DateUtils.dateOnly(DateTime.now());
    final start = DateTime.tryParse(state.fixedStart ?? '');
    final limit = DateUtils.addDaysToDate(today, 730);
    return TpFormSection(
      title: '日期',
      footer: state.totalDays > 0 ? '共 ${state.totalDays} 天' : null,
      children: [
        TpCompactDateField(
          label: '開始',
          buttonKey: const ValueKey('create-date-start'),
          value: start,
          firstDate: today,
          lastDate: limit,
          group: group,
          enabled: ctrl.editingEnabled,
          onChanged: (date) => ctrl.setFixedStart(_ymd(date)),
        ),
        // 結束日上限 = 開始日 + 29 天（含頭尾共 30 天），不讓使用者選到「建立」會靜默停用的日期。
        TpCompactDateField(
          label: '結束',
          buttonKey: const ValueKey('create-date-end'),
          value: DateTime.tryParse(state.fixedEnd ?? ''),
          firstDate: start ?? today,
          lastDate: start == null ? limit : DateUtils.addDaysToDate(start, 29),
          group: group,
          enabled: ctrl.editingEnabled,
          errorKey: const ValueKey('create-date-error'),
          errorText: state.dateError,
          onChanged: (date) => ctrl.setFixedEnd(_ymd(date)),
        ),
      ],
    );
  }
}

/// 名稱在左、減少／數字／增加在右。
class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.count,
    required this.onChanged,
    this.name = '',
    this.countKey,
    this.minusKey,
    this.plusKey,
  });

  final String label;
  final int count;
  final ValueChanged<int>? onChanged;

  /// 讀屏名稱裡的對象（「減少東京天數」）。
  final String name;
  final Key? countKey;
  final Key? minusKey;
  final Key? plusKey;

  @override
  Widget build(BuildContext context) => TpFormRow(
    label: label,
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: minusKey,
          tooltip: '減少$name天數',
          onPressed: onChanged == null ? null : () => onChanged!(count - 1),
          icon: const Icon(CupertinoIcons.minus_circle),
        ),
        Text(
          '$count',
          key: countKey,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        IconButton(
          key: plusKey,
          tooltip: '增加$name天數',
          onPressed: onChanged == null ? null : () => onChanged!(count + 1),
          icon: const Icon(CupertinoIcons.add_circled),
        ),
      ],
    ),
  );
}

class _FlexibleDate extends StatelessWidget {
  const _FlexibleDate({required this.state, required this.ctrl});

  final CreateTripState state;
  final CreateTripController ctrl;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final months = [
      for (var i = 0; i < 6; i++) DateTime(now.year, now.month + i),
    ];
    return TpFormSection(
      title: '日期',
      footer: '共 ${state.totalDays} 天',
      children: [
        _StepperRow(
          label: '天數',
          count: state.flexDayCount,
          minusKey: const ValueKey('create-flex-minus'),
          countKey: const ValueKey('create-flex-count'),
          plusKey: const ValueKey('create-flex-plus'),
          onChanged: ctrl.editingEnabled ? ctrl.setFlexDayCount : null,
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: TpSpacing.s4,
            vertical: TpSpacing.s2,
          ),
          child: SizedBox(
            width: double.infinity,
            child: Wrap(
              spacing: TpSpacing.s2,
              children: [
                for (final m in months)
                  TpChip(
                    label: '${m.year}/${m.month}',
                    selected:
                        state.flexYear == m.year && state.flexMonth == m.month,
                    onPressed: ctrl.editingEnabled
                        ? () => ctrl.setFlexMonth(m.year, m.month)
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _DayQuotaSection extends StatelessWidget {
  const _DayQuotaSection({required this.state, required this.ctrl});

  final CreateTripState state;
  final CreateTripController ctrl;

  @override
  Widget build(BuildContext context) => TpFormSection(
    title: '每地天數（共 ${state.totalDays} 天）',
    children: [
      for (final (i, d) in state.destinations.indexed)
        _StepperRow(
          label: d.name,
          name: d.name,
          count: d.dayQuota ?? 1,
          onChanged: ctrl.editingEnabled ? (n) => ctrl.setQuota(i, n) : null,
        ),
    ],
  );
}

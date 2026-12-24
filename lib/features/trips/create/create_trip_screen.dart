/// 建立行程:目的地優先(POI 搜尋 + 熱門 chips + 拖曳)→ 日期模式(固定/彈性)
/// → 每地天數(≥2 目的地)→ 想做什麼(description)→ 送出。
library;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/adaptive.dart';
import '../../../app/adaptive_content.dart';
import '../../../app/app_feedback.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_chip.dart';
import '../../../ui/tp_app_bar.dart';
import '../../../ui/tp_segmented_control.dart';
import '../../offline/offline_sync.dart';
import '../trip_currencies.dart';
import '../../../app/my_trips.dart';
import '../widgets/destination_picker.dart';
import '../widgets/trip_country_section.dart';
import '../widgets/trip_currency_section.dart';
import 'create_trip_controller.dart';
import '../../../ui/tp_button.dart';

class CreateTripScreen extends ConsumerStatefulWidget {
  const CreateTripScreen({super.key});

  @override
  ConsumerState<CreateTripScreen> createState() => _CreateTripScreenState();
}

class _CreateTripScreenState extends ConsumerState<CreateTripScreen> {
  final _desc = TextEditingController();
  final _dismissController = AppUnsavedChangesController();

  @override
  void dispose() {
    _desc.dispose();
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

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(createTripControllerProvider);
    ref.watch(currencyOptionsProvider);
    final basicsReady = state.destinations.isNotEmpty && state.totalDays > 0;

    return AppUnsavedChangesGuard(
      controller: _dismissController,
      hasChanges: _ctrl.hasChanges,
      dismissalEnabled: _ctrl.editingEnabled,
      child: Scaffold(
        appBar: TpAppBar(
          role: TpAppBarRole.modalForm,
          title: const Text('新增行程'),
          onCancel: _dismissController.requestPop,
          primaryActionLabel: '新增',
          primaryActionKey: const ValueKey('create-submit'),
          primaryActionEnabled: _ctrl.canSubmit,
          onPrimaryAction: _submit,
        ),
        body: AppAdaptiveContent(
          maxWidth: AppContentWidth.form,
          contentKey: const ValueKey('create-trip-content'),
          child: Column(
            children: [
              if (_ctrl.submitting)
                Semantics(liveRegion: true, child: const Text('新增中…')),
              if (_ctrl.isSaved)
                Semantics(liveRegion: true, child: const Text('已新增，正在開啟行程…')),
              if (_ctrl.error != null)
                Semantics(
                  liveRegion: true,
                  child: Column(
                    children: [
                      Text(
                        _ctrl.error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                      TextButton(onPressed: _submit, child: const Text('重試')),
                    ],
                  ),
                ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(TpSpacing.s4),
                  children: [
                    _sectionTitle(context, '目的地'),
                    DestinationPicker(
                      enabled: _ctrl.editingEnabled,
                      destinations: state.destinations,
                      onAdd: _ctrl.addDestination,
                      onRemove: _ctrl.removeDestination,
                      onReorder: _ctrl.reorderDestination,
                    ),
                    const SizedBox(height: TpSpacing.s5),
                    _sectionTitle(context, '國家'),
                    TripCountrySection(
                      enabled: _ctrl.editingEnabled,
                      selected: state.countries,
                      suggested: state.suggestedCountries,
                      hasDestinations: state.destinations.isNotEmpty,
                      onAdd: _ctrl.addCountry,
                      onRemove: _ctrl.removeCountry,
                    ),
                    if (state.destinations.isNotEmpty ||
                        state.countries.isNotEmpty) ...[
                      const SizedBox(height: TpSpacing.s5),
                      _sectionTitle(context, '幣別'),
                      CurrencyOptionsBuilder(
                        builder: (context, currencies) {
                          final online = ref.watch(deviceOnlineProvider);
                          return TripCurrencySection(
                            currencies: currencies,
                            value: state.currencyDraft(currencies),
                            suggested: state.suggestedCurrencies(currencies),
                            enabled: _ctrl.editingEnabled && online,
                            notice: online ? null : kCurrencyOfflineNotice,
                            onChanged: _ctrl.setCurrencies,
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: TpSpacing.s5),
                    _sectionTitle(context, '日期'),
                    _DateModeSection(state: state, ctrl: _ctrl),
                    if (state.destinations.length >= 2) ...[
                      const SizedBox(height: TpSpacing.s5),
                      _sectionTitle(context, '每地天數（共 ${state.totalDays} 天）'),
                      _DayQuotaSection(state: state, ctrl: _ctrl),
                    ],
                    if (!basicsReady) ...[
                      const SizedBox(height: TpSpacing.s4),
                      Text(
                        '先選好目的地與日期，接著可補充偏好。',
                        key: const ValueKey('create-next-step-hint'),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (basicsReady) ...[
                      const SizedBox(height: TpSpacing.s5),
                      ExpansionTile(
                        key: const ValueKey('create-more-needs'),
                        expansionAnimationStyle: AnimationStyle(
                          duration: TpMotion.resolve(
                            context,
                            const Duration(milliseconds: 200),
                          ),
                        ),
                        tilePadding: EdgeInsets.zero,
                        childrenPadding: const EdgeInsets.only(
                          bottom: TpSpacing.s2,
                        ),
                        title: Text(
                          '更多需求（選填）',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        subtitle: const Text('餐飲、購物或旅行節奏等偏好'),
                        children: [
                          TextField(
                            key: const ValueKey('create-desc'),
                            enabled: _ctrl.editingEnabled,
                            controller: _desc,
                            minLines: 2,
                            maxLines: 5,
                            maxLength: 2000,
                            decoration: const InputDecoration(
                              hintText: '例如：想吃道地拉麵、逛二手書店…',
                              border: OutlineInputBorder(),
                            ),
                            onChanged: _ctrl.setDescription,
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: TpSpacing.s4),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String t) => Padding(
    padding: const EdgeInsets.only(bottom: TpSpacing.s2),
    child: Text(t, style: Theme.of(context).textTheme.titleMedium),
  );
}

class _DateModeSection extends StatelessWidget {
  const _DateModeSection({required this.state, required this.ctrl});

  final CreateTripState state;
  final CreateTripController ctrl;

  String _ymd(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String _dateLabel(BuildContext context, String? value, String fallback) {
    final date = value == null ? null : DateTime.tryParse(value);
    return date == null ? fallback : formatAppFullDate(context, date);
  }

  Future<void> _pickFixed(BuildContext context, {required bool isStart}) async {
    final now = DateTime.now();
    final first = isStart
        ? now
        : (state.fixedStart != null ? DateTime.parse(state.fixedStart!) : now);
    // 結束日上限 = 開始日 + 29 天（含頭尾共 30 天），不讓使用者選到「新增」會靜默停用的日期。
    final lastDate = !isStart && state.fixedStart != null
        ? DateTime.parse(state.fixedStart!).add(const Duration(days: 29))
        : now.add(const Duration(days: 730));
    final picked = await showAppDatePicker(
      context,
      initialDate: first,
      firstDate: first,
      lastDate: lastDate,
    );
    if (picked == null) return;
    if (isStart) {
      ctrl.setFixedStart(_ymd(picked));
    } else {
      ctrl.setFixedEnd(_ymd(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpSegmentedControl<TripDateMode>(
          value: state.dateMode,
          options: const {
            TripDateMode.fixed: '固定日期',
            TripDateMode.flexible: '大概時間',
          },
          onChanged: !ctrl.editingEnabled ? null : ctrl.setDateMode,
        ),
        const SizedBox(height: TpSpacing.s3),
        if (state.dateMode == TripDateMode.fixed)
          Row(
            children: [
              Expanded(
                child: TpButton(
                  key: const ValueKey('create-date-start'),
                  label: _dateLabel(context, state.fixedStart, '開始日期'),
                  onPressed: !ctrl.editingEnabled
                      ? null
                      : () => _pickFixed(context, isStart: true),
                  size: TpButtonSize.value,
                  role: TpButtonRole.secondary,
                ),
              ),
              const SizedBox(width: TpSpacing.s2),
              Expanded(
                child: TpButton(
                  key: const ValueKey('create-date-end'),
                  label: _dateLabel(context, state.fixedEnd, '結束日期'),
                  onPressed: !ctrl.editingEnabled
                      ? null
                      : () => _pickFixed(context, isStart: false),
                  size: TpButtonSize.value,
                  role: TpButtonRole.secondary,
                ),
              ),
            ],
          )
        else
          _FlexibleDate(state: state, ctrl: ctrl),
        if (state.dateError != null)
          Padding(
            padding: const EdgeInsets.only(top: TpSpacing.s2),
            child: Semantics(
              liveRegion: true,
              child: Text(
                state.dateError!,
                key: const ValueKey('create-date-error'),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ),
      ],
    );
  }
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text('天數'),
            const Spacer(),
            IconButton(
              key: const ValueKey('create-flex-minus'),
              tooltip: '減少天數',
              onPressed: !ctrl.editingEnabled
                  ? null
                  : () => ctrl.setFlexDayCount(state.flexDayCount - 1),
              icon: const Icon(CupertinoIcons.minus_circle),
            ),
            Text(
              '${state.flexDayCount}',
              key: const ValueKey('create-flex-count'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            IconButton(
              key: const ValueKey('create-flex-plus'),
              tooltip: '增加天數',
              onPressed: !ctrl.editingEnabled
                  ? null
                  : () => ctrl.setFlexDayCount(state.flexDayCount + 1),
              icon: const Icon(CupertinoIcons.add_circled),
            ),
          ],
        ),
        Wrap(
          spacing: TpSpacing.s2,
          children: [
            for (final m in months)
              TpChip(
                label: '${m.year}/${m.month}',
                selected:
                    state.flexYear == m.year && state.flexMonth == m.month,
                onPressed: !ctrl.editingEnabled
                    ? null
                    : () => ctrl.setFlexMonth(m.year, m.month),
              ),
          ],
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
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var i = 0; i < state.destinations.length; i++)
          Row(
            children: [
              Expanded(child: Text(state.destinations[i].name)),
              IconButton(
                tooltip: '減少${state.destinations[i].name}天數',
                onPressed: !ctrl.editingEnabled
                    ? null
                    : () => ctrl.setQuota(
                        i,
                        (state.destinations[i].dayQuota ?? 1) - 1,
                      ),
                icon: const Icon(CupertinoIcons.minus_circle),
              ),
              Text('${state.destinations[i].dayQuota ?? 1}'),
              IconButton(
                tooltip: '增加${state.destinations[i].name}天數',
                onPressed: !ctrl.editingEnabled
                    ? null
                    : () => ctrl.setQuota(
                        i,
                        (state.destinations[i].dayQuota ?? 1) + 1,
                      ),
                icon: const Icon(CupertinoIcons.add_circled),
              ),
            ],
          ),
      ],
    );
  }
}

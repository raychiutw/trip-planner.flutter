/// 編輯行程:名稱、目的地與國家、日期、天數、發布、描述、語言與幣別,即時儲存(見 GLOSSARY)。
/// 只有「完成」:未送出的變更會先送完,失敗則攔截,讓使用者重試或放棄。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/adaptive.dart';
import '../../../app/app_feedback.dart';
import '../../../app/app_form_page.dart';
import '../../../app/app_loading_skeleton.dart';
import '../../../models/day.dart';
import '../../../models/expense_ledger.dart';
import '../../../models/segment.dart';
import '../../../models/trip_countries.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_activity_indicator.dart';
import '../../../ui/tp_picker_field.dart';
import '../../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../../ui/tp_compact_date_field.dart';
import '../../../ui/tp_compact_time_field.dart' show TpTimeFieldGroup;
import '../../../ui/tp_action_item.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_more_menu.dart';
import '../widgets/destination_picker.dart';
import '../../expense/expense_providers.dart';
import '../../trip_detail/trip_providers.dart';
import '../../trip_detail/widgets/day_card.dart' show dayTotalDistanceM;
import '../../offline/offline_sync.dart';
import '../trip_currencies.dart';
import '../trip_form_logic.dart';
import '../widgets/trip_country_section.dart';
import '../widgets/trip_currency_section.dart';
import 'edit_trip_controller.dart';
import 'trip_expense_settings_controller.dart';
import '../../../models/display_format.dart';
import '../../../ui/tp_button.dart';

const _publicNote = '任何知道網址的人都能看到完整行程，包含訂位資訊、備註與緊急聯絡人。';

const _langs = {'zh-TW': '繁體中文（台灣）', 'en': 'English', 'ja': '日本語'};

class EditTripScreen extends ConsumerStatefulWidget {
  const EditTripScreen({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<EditTripScreen> createState() => _EditTripScreenState();
}

class _EditTripScreenState extends ConsumerState<EditTripScreen> {
  final _titleCtl = TextEditingController();
  final _descCtl = TextEditingController();
  final _titleFocus = FocusNode();
  final _descFocus = FocusNode();
  bool _seeded = false;
  bool _discard = false;
  bool _finishing = false;
  bool _titleHintHidden = false;
  bool _shiftedLast = false;
  DateTime? _pendingStart;
  final _startFieldKey = GlobalKey();
  final _dates = TpTimeFieldGroup();

  EditTripController get _ctrl =>
      ref.read(editTripControllerProvider(widget.tripId).notifier);

  @override
  void initState() {
    super.initState();
    // 文字欄位失焦即送出;打字中不送。
    _titleFocus.addListener(_onBlur(_titleFocus));
    _descFocus.addListener(_onBlur(_descFocus));
  }

  VoidCallback _onBlur(FocusNode node) => () {
    if (!node.hasFocus) unawaited(_ctrl.save());
  };

  @override
  void dispose() {
    _titleCtl.dispose();
    _descCtl.dispose();
    _titleFocus.dispose();
    _descFocus.dispose();
    _dates.dispose();
    super.dispose();
  }

  /// 載入完成後把初值灌進欄位一次;之後欄位文字由使用者主導。
  void _seed(EditTripState state) {
    if (state.loading || state.loadFailed) {
      _seeded = false;
      return;
    }
    if (_seeded) return;
    _seeded = true;
    _titleCtl.text = state.title;
    _descCtl.text = state.description;
  }

  /// 「完成」與系統返回共用:先把未送出的變更送完;失敗就攔截讓使用者選重試或放棄。
  Future<void> _finish() async {
    if (_finishing) return;
    final ctrl = _ctrl;
    if (_pendingShift(ref.read(editTripControllerProvider(widget.tripId))) !=
        null) {
      final discard = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '新日期還沒有套用',
        message: '離開後，行程日期會維持原樣。',
        confirmLabel: '捨棄變更',
        cancelLabel: '繼續編輯',
      );
      if (!discard || !mounted) return;
      setState(() => _pendingStart = null);
    }
    setState(() => _finishing = true);
    try {
      if (ref.read(editTripControllerProvider(widget.tripId)).titleBlank) {
        ctrl.restoreTitle();
        _titleCtl.text = ref
            .read(editTripControllerProvider(widget.tripId))
            .title;
      }
      while (!await ctrl.flush()) {
        if (!mounted) return;
        setState(() => _finishing = false);
        final fields = ctrl.unsentFields.map((f) => f.label).join('、');
        final discard = await showAppDestructiveConfirm(
          context,
          source: TpDestructiveConfirmSource.direct,
          title: '有變更尚未送出',
          message: '$fields還沒有送出成功。要再試一次，還是放棄這些變更並離開？',
          confirmLabel: '放棄變更',
          cancelLabel: '重試',
        );
        if (!mounted) return;
        if (discard) {
          setState(() => _discard = true);
          break;
        }
        setState(() => _finishing = true);
      }
      if (!mounted) return;
      HapticFeedback.lightImpact();
      setState(() => _finishing = false);
      // 等 PopScope 依最新狀態重建,再真的離開。
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) closeAppRouteOrSheet(context);
    } finally {
      if (mounted) setState(() => _finishing = false);
    }
  }

  /// 欄位旁的就地錯誤:只出現在送出失敗且仍未生效的欄位,附重試。
  /// 多個欄位同時失敗時只在畫面最上方的那個欄位顯示一份(錯誤是整體的,重試也一律送全部)。
  Widget _fieldError(EditTripState state, EditField field) {
    final ctrl = _ctrl;
    final error = ctrl.saveError;
    // EditField 宣告順序即畫面由上到下的順序。
    final unsent = EditField.values.where(ctrl.unsentFields.contains);
    if (error == null || unsent.isEmpty || unsent.first != field) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s4,
        0,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      child: Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Expanded(
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
            TextButton(
              key: ValueKey('edit-retry-${field.name}'),
              onPressed: state.saving ? null : () => unawaited(ctrl.save()),
              child: const Text('重試'),
            ),
          ],
        ),
      ),
    );
  }

  /// 離散操作(切換、選擇、增減目的地):改完立刻送。
  void _commitNow(VoidCallback change) {
    change();
    unawaited(_ctrl.save());
  }

  Future<void> _setPublished(bool value) async {
    if (value) {
      final confirmed = await showAppConfirm(
        context,
        title: '公開這個行程？',
        message: '公開後，$_publicNote',
        confirmLabel: '公開',
      );
      if (!confirmed || !mounted) return;
    }
    _commitNow(() => _ctrl.setPublished(value));
  }

  /// 下一步裡的自動儲存失敗，跟主頁同一份訊息。
  String? get _stepError => _ctrl.unsentFields.isEmpty ? null : _ctrl.saveError;

  void _openDestinations() => pushAppFormStep<void>(
    context,
    (_) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(editTripControllerProvider(widget.tripId));
        return DestinationPicker(
          destinations: state.destinations,
          onAdd: (d) => _commitNow(() => _ctrl.addDestination(d)),
          onRemove: (i) => _commitNow(() => _ctrl.removeDestination(i)),
          onReorder: (o, n) => _commitNow(() => _ctrl.reorderDestination(o, n)),
          error: _stepError,
          onRetry: () => unawaited(_ctrl.save()),
        );
      },
    ),
  );

  void _openCountries() => pushAppFormStep<void>(
    context,
    (_) => Consumer(
      builder: (context, ref, _) {
        final state = ref.watch(editTripControllerProvider(widget.tripId));
        return AppFormPage.step(
          title: '國家',
          error: _stepError,
          onRetry: () => unawaited(_ctrl.save()),
          children: [
            TripCountrySection(
              selected: state.countries,
              suggested: state.suggestedCountries,
              hasDestinations: state.destinations.isNotEmpty,
              onAdd: (code) => _commitNow(() => _ctrl.addCountry(code)),
              onRemove: (code) => _commitNow(() => _ctrl.removeCountry(code)),
            ),
          ],
        );
      },
    ),
  );

  /// 只記下選好的日期並列出結果，按「套用新日期」才送出。
  void _pickStart(DateTime date) {
    _dates.value = null;
    setState(() => _pendingStart = date);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _startFieldKey.currentContext;
      if (field == null) return;
      unawaited(
        Scrollable.ensureVisible(
          field,
          duration: TpMotion.resolve(field, TpMotion.normal),
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ),
      );
    });
  }

  Future<void> _applyShift(String startDate) async {
    setState(() => _shiftedLast = true);
    final ok = await _ctrl.shiftStartDate(startDate);
    if (!mounted || !ok) return;
    setState(() => _pendingStart = null);
    showAppNotice(context, '出發日期已變更為 ${formatMonthDay(startDate)}');
  }

  /// 選好但還沒套用的平移；沒選或選回原本的日期是 null。
  _DateShift? _pendingShift(EditTripState state) {
    final start = _pendingStart;
    if (start == null) return null;
    final shift = _DateShift.of(state.days, start);
    return shift == null || shift.delta == 0 ? null : shift;
  }

  Future<void> _changeDays(Future<bool> Function() change, String done) async {
    _shiftedLast = false;
    final ok = await change();
    if (mounted && ok) showAppNotice(context, done);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(editTripControllerProvider(widget.tripId));
    final ctrl = _ctrl;
    ref.watch(recentDestinationsProvider);
    _seed(state);

    if (state.loadFailed) {
      return AppFormPage.viewer(
        title: '編輯行程',
        body: _LoadError(onRetry: ctrl.retryLoad),
      );
    }
    return AppFormPage.autoSave(
      title: '編輯行程',
      doneKey: const ValueKey('edit-done'),
      onDone: () => unawaited(_finish()),
      hasChanges:
          !_discard && (ctrl.hasChanges || _pendingShift(state) != null),
      busy: _finishing || state.shifting,
      status: state.saving ? '儲存中…' : null,
      body: state.loading
          ? const SafeArea(
              child: AppListLoadingSkeleton(key: ValueKey('edit-trip-loading')),
            )
          : null,
      children: state.loading ? const [] : _form(state, ctrl),
    );
  }

  List<Widget> _form(EditTripState state, EditTripController ctrl) {
    final hasPlace = state.destinations.isNotEmpty;
    final dated = state.days.every((day) => _parseIsoDate(day.date) != null);
    final firstDay = dated ? _parseIsoDate(state.days.firstOrNull?.date) : null;
    final suggestedTitle = suggestTripTitle(
      state.destinations,
      state.startDate,
    );
    return [
      TpFormSection(
        error: state.titleBlank ? '行程名稱不能是空白' : null,
        children: [
          TpFormTextField(
            fieldKey: const ValueKey('edit-title'),
            controller: _titleCtl,
            focusNode: _titleFocus,
            label: '行程名稱',
            hint: suggestedTitle,
            onChanged: (value) {
              _titleHintHidden = true;
              ctrl.setTitle(value);
            },
          ),
          if (suggestedTitle != null &&
              suggestedTitle != state.title &&
              ctrl.destinationsChanged &&
              !_titleHintHidden)
            _titleSuggestion(suggestedTitle),
          TpFormRow(
            key: const ValueKey('edit-destinations'),
            label: '目的地',
            value: hasPlace
                ? state.destinations.map((d) => d.name).join('、')
                : '選擇',
            onTap: _openDestinations,
          ),
          TpFormRow(
            key: const ValueKey('edit-countries'),
            label: '國家',
            value: state.countries.isEmpty
                ? '選擇'
                : state.countries.map(countryName).join('、'),
            onTap: _openCountries,
          ),
        ],
      ),
      _fieldError(state, EditField.title),
      _fieldError(state, EditField.destinations),
      _fieldError(state, EditField.countries),
      if (firstDay != null) _dateSection(state, firstDay),
      _DayManagementSection(
        days: state.days,
        segments: switch (ref.watch(tripSegmentsProvider(widget.tripId))) {
          AsyncData(:final value) => value,
          _ => const [],
        },
        mutating: state.daysMutating,
        enabled: !state.daysMutating && !state.shifting,
        error: _shiftedLast ? null : state.error,
        onAddStart: () =>
            unawaited(_changeDays(() => ctrl.addDay('start'), '已在最前加入一天')),
        onAddEnd: () =>
            unawaited(_changeDays(() => ctrl.addDay('end'), '已在最後加入一天')),
        onCreateMissingDay: (date) => unawaited(
          _changeDays(
            () => ctrl.addMissingDay(date),
            '已加回 ${formatMonthDay(date)}',
          ),
        ),
        onDelete: (day) {
          _shiftedLast = false;
          unawaited(_deleteDay(ctrl, day));
        },
      ),
      TpFormSection(
        title: '發布',
        footer: state.published ? _publicNote : '目前只有旅伴看得到。公開後，$_publicNote',
        children: [
          SwitchListTile.adaptive(
            key: const ValueKey('edit-published'),
            title: const Text('公開行程'),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            value: state.published,
            onChanged: (v) => unawaited(_setPublished(v)),
          ),
        ],
      ),
      _fieldError(state, EditField.published),
      TpFormSection(
        title: '描述',
        children: [
          TpFormTextField(
            fieldKey: const ValueKey('edit-desc'),
            controller: _descCtl,
            focusNode: _descFocus,
            label: '描述',
            hint: '給搜尋引擎看的描述（選填）',
            minLines: 2,
            maxLines: 5,
            maxLength: 2000,
            onChanged: ctrl.setDescription,
          ),
        ],
      ),
      _fieldError(state, EditField.description),
      TpFormSection(
        title: '預設',
        children: [
          TpPickerField<String>(
            key: const ValueKey('edit-lang'),
            label: '顯示語言',
            grouped: true,
            value: state.lang,
            options: _langs,
            onChanged: (v) => _commitNow(() => ctrl.setLang(v)),
          ),
          _CurrencyRow(tripId: widget.tripId),
        ],
      ),
      _fieldError(state, EditField.lang),
    ];
  }

  Widget _titleSuggestion(String title) => TpFormRow(
    key: const ValueKey('edit-title-suggestion'),
    label: '目的地已變更，要更新名稱為「$title」？',
    trailing: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: TpSpacing.s2,
      children: [
        TpButton(
          label: '忽略',
          size: TpButtonSize.inline,
          role: TpButtonRole.secondary,
          onPressed: () => setState(() => _titleHintHidden = true),
        ),
        TpButton(
          label: '套用',
          size: TpButtonSize.inline,
          role: TpButtonRole.secondary,
          onPressed: () {
            setState(() => _titleHintHidden = true);
            _titleCtl.text = title;
            _commitNow(() => _ctrl.setTitle(title));
          },
        ),
      ],
    ),
  );

  Widget _dateSection(EditTripState state, DateTime firstDay) {
    final shift = _pendingShift(state);
    return TpFormSection(
      title: '日期',
      footer: '改開始日期會把整趟行程一起平移，停留點與每日時段保留。',
      error: _shiftedLast ? state.error : null,
      children: [
        TpCompactDateField(
          key: _startFieldKey,
          label: '開始',
          buttonKey: const ValueKey('edit-shift-days'),
          value: shift?.start ?? firstDay,
          firstDate: DateTime(2000),
          lastDate: DateTime(DateTime.now().year + 10, 12, 31),
          group: _dates,
          enabled: !state.shifting && !state.daysMutating,
          onChanged: _pickStart,
        ),
        if (shift != null) ...[
          TpFormRow(
            key: const ValueKey('edit-shift-preview'),
            label: shift.newRange,
            subtitle:
                '原本是 ${shift.oldRange}，'
                '整趟往${shift.delta > 0 ? '後' : '前'} ${shift.delta.abs()} 天',
            trailing: TpButton(
              key: const ValueKey('edit-shift-apply'),
              label: '套用新日期',
              size: TpButtonSize.inline,
              busy: state.shifting,
              busyLabel: '變更中',
              onPressed: state.daysMutating
                  ? null
                  : () => unawaited(_applyShift(_formatIsoDate(shift.start))),
            ),
          ),
          for (final move in shift.moves)
            TpFormRow(
              key: ValueKey('edit-shift-day-${move.dayNum}'),
              label: dayLabel(move.dayNum),
              value: '${move.from}→ ${move.to}',
            ),
        ],
      ],
    );
  }

  Future<void> _deleteDay(
    EditTripController controller,
    TripDay day, {
    bool requiresConfirmation = true,
  }) async {
    final label = dayLabel(day.dayNum, title: day.displayTitle);
    if (requiresConfirmation) {
      final name = dayLabel(day.dayNum);
      final date = formatMonthDay(day.date);
      final subject = date == null ? name : '$name（$date）';
      final stops = day.timeline.length;
      final last = ref
          .read(editTripControllerProvider(widget.tripId))
          .days
          .lastOrNull;
      final confirmed = await showAppDestructiveConfirm(
        context,
        source: TpDestructiveConfirmSource.direct,
        title: '刪除 $name？',
        message: [
          stops > 0
              ? '$subject目前有 $stops 個停留點。確認後將同時刪除這些停留點與排程，此操作不可復原。'
              : '$subject目前是空的。確認移除？',
          if (last != null && day.dayNum < last.dayNum)
            '後續天數的 Day 編號會往前遞補（日期保留，可能會留下空檔的日子）。',
        ].join('\n'),
        confirmLabel: '刪除 $name',
      );
      if (!confirmed || !mounted) return;
    }

    final result = await controller.deleteDay(day);
    if (!mounted) return;
    if (result == null) {
      showAppError(
        context,
        '刪除「$label」失敗，請稍後再試',
        onRetry: () => unawaited(_deleteDay(controller, day)),
      );
      return;
    }
    _handleDayDeletionResult(controller, day, result);
  }

  void _handleDayDeletionResult(
    EditTripController controller,
    TripDay day,
    DayDeletionResult result,
  ) {
    final label = dayLabel(day.dayNum, title: day.displayTitle);
    switch (result.resolution) {
      case DayDeletionResolution.committed:
        showAppNotice(
          context,
          _dayDeletedMessage(day, result.removedEntryCount),
        );
        return;
      case DayDeletionResolution.targetStillPresent:
        final latestDay = controller.dayById(day.id) ?? day;
        final latestLabel = dayLabel(
          latestDay.dayNum,
          title: latestDay.displayTitle,
        );
        showAppError(
          context,
          '無法確認「$latestLabel」已刪除；重新整理後仍找到同一個行程日',
          onRetry: () =>
              unawaited(_retryDayDeletionWithFreshIdentity(controller, day.id)),
        );
        return;
      case DayDeletionResolution.verificationRequired:
        final commitKnown = result.removedEntryCount != null;
        showAppError(
          context,
          commitKnown ? '「$label」已刪除，但無法重新整理行程日' : '無法確認「$label」是否已刪除，請重試確認',
          allowDismiss: false,
          onRetry: () =>
              unawaited(_retryDayDeletionResolution(controller, day)),
        );
        return;
    }
  }

  Future<void> _retryDayDeletionResolution(
    EditTripController controller,
    TripDay day,
  ) async {
    final result = await controller.resolvePendingDayDeletion();
    if (!mounted) return;
    if (result == null) {
      showAppError(
        context,
        '無法確認行程日刪除結果，請再試一次',
        allowDismiss: false,
        onRetry: () => unawaited(_retryDayDeletionResolution(controller, day)),
      );
      return;
    }
    _handleDayDeletionResult(controller, day, result);
  }

  Future<void> _retryDayDeletionWithFreshIdentity(
    EditTripController controller,
    int targetId,
  ) async {
    final refreshed = await controller.refreshDaysForDeletionRetry();
    if (!mounted) return;
    if (!refreshed) {
      showAppError(
        context,
        '無法重新確認行程日，請再試一次',
        allowDismiss: false,
        onRetry: () =>
            unawaited(_retryDayDeletionWithFreshIdentity(controller, targetId)),
      );
      return;
    }

    final latestDay = controller.dayById(targetId);
    if (latestDay == null) {
      showAppNotice(context, '此行程日已不存在');
      return;
    }
    await _deleteDay(controller, latestDay);
  }

  String _dayDeletedMessage(TripDay day, int? removedEntryCount) =>
      removedEntryCount != null && removedEntryCount > 0
      ? '${dayLabel(day.dayNum)} 已刪除（連同 $removedEntryCount 個停留點）'
      : '${dayLabel(day.dayNum)} 已刪除';
}

/// 整趟平移的預覽：每天各自加上相同天數，中間缺的日子照樣留著。
class _DateShift {
  const _DateShift._(this.start, this.delta, this.moves);

  /// 有任何一天沒有日期時無法平移，回 null。
  static _DateShift? of(List<TripDay> days, DateTime start) {
    final dates = [for (final day in days) ?_parseIsoDate(day.date)];
    if (dates.isEmpty || dates.length != days.length) return null;
    final from = DateTime.utc(start.year, start.month, start.day);
    final delta = from.difference(dates.first).inDays;
    String short(DateTime date) =>
        formatMonthDayWeekday(_formatIsoDate(date)) ?? '';
    return _DateShift._(from, delta, [
      for (final (index, day) in days.indexed)
        (
          dayNum: day.dayNum,
          from: short(dates[index]),
          to: short(dates[index].add(Duration(days: delta))),
        ),
    ]);
  }

  final DateTime start;
  final int delta;
  final List<({int dayNum, String from, String to})> moves;

  String get oldRange => '${moves.first.from}–${moves.last.from}';
  String get newRange => '${moves.first.to}–${moves.last.to}';
}

/// 主頁上的「旅行幣別」列；點進去才載入清單與修改。
class _CurrencyRow extends ConsumerWidget {
  const _CurrencyRow({required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(tripExpenseSettingsControllerProvider(tripId));
    ref.watch(currencyOptionsProvider);
    final settings = state.settings;
    return TpFormRow(
      key: const ValueKey('edit-currencies'),
      label: '旅行幣別',
      value: settings == null
          ? (state.loadFailed ? '讀不到' : '載入中…')
          : state.unconfirmed
          ? '還沒確認'
          : travelCurrenciesLabel(settings.draft),
      onTap: () => pushAppFormStep<void>(
        context,
        (_) => AppFormPage.step(
          title: '旅行幣別',
          children: [_CurrencySettings(tripId: tripId)],
        ),
      ),
    );
  }
}

class _CurrencySettings extends ConsumerWidget {
  const _CurrencySettings({required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final countries = ref.watch(
      editTripControllerProvider(tripId).select((s) => s.countries),
    );
    final provider = tripExpenseSettingsControllerProvider(tripId);
    final state = ref.watch(provider);
    final ctrl = ref.read(provider.notifier);
    final canEdit = canWriteLedger(
      loadedLedger(ref.watch(expenseLedgerProvider(tripId))),
    );
    final online = ref.watch(deviceOnlineProvider);
    return CurrencyOptionsBuilder(
      builder: (context, currencies) {
        final settings = state.settings;
        if (settings == null) {
          return state.loadFailed
              ? Row(
                  key: const ValueKey('trip-currency-settings-error'),
                  children: [
                    const Expanded(child: Text('幣別設定讀不到。')),
                    TextButton(
                      onPressed: ctrl.retryLoad,
                      child: const Text('重試'),
                    ),
                  ],
                )
              : const Text('正在載入幣別…');
        }
        final suggestion = suggestCurrencies(
          countries,
          currencies,
          settings.homeCurrency,
        );
        return TripCurrencySection(
          currencies: currencies,
          value: state.draft(suggestion)!,
          suggested: state.unconfirmed ? suggestion : const [],
          enabled: online && !state.saving,
          notice: !online
              ? kCurrencyOfflineNotice
              : state.unconfirmed
              ? (canEdit
                    ? '這趟行程還沒設定旅行幣別。以下依國家建議，確認後就能開始記帳。'
                    : '這趟行程還沒設定旅行幣別，以下是依國家的建議。')
              : null,
          error: state.error,
          onChanged: canEdit
              ? (next) => unawaited(ctrl.save(next, currencies))
              : null,
          onConfirm: canEdit && state.unconfirmed
              ? () => unawaited(ctrl.confirm(suggestion, currencies))
              : null,
        );
      },
    );
  }
}

class _DayManagementSection extends StatelessWidget {
  const _DayManagementSection({
    required this.days,
    required this.segments,
    required this.mutating,
    required this.enabled,
    required this.error,
    required this.onAddStart,
    required this.onAddEnd,
    required this.onCreateMissingDay,
    required this.onDelete,
  });

  final List<TripDay> days;
  final List<TripSegment> segments;
  final bool mutating;
  final bool enabled;
  final String? error;
  final VoidCallback onAddStart;
  final VoidCallback onAddEnd;
  final ValueChanged<String> onCreateMissingDay;
  final ValueChanged<TripDay> onDelete;

  Widget _dayRow(TripDay day) {
    final name = day.label?.trim() ?? '';
    final date = formatMonthDayWeekday(day.date);
    final km = (dayTotalDistanceM(day, segments) / 1000).round();
    return TpFormRow(
      key: ValueKey('edit-day-${day.dayNum}'),
      leading: _DayBadge(day.dayNum),
      label: name.isNotEmpty ? name : date ?? dayLabel(day.dayNum),
      subtitle: [
        if (name.isNotEmpty && date != null) '$date· ',
        day.timeline.isEmpty ? '沒有停留點' : '${day.timeline.length} 個停留點',
        if (km > 0) ' · $km\u00a0km',
      ].join(),
      trailing: days.length < 2
          ? null
          : TpMoreMenuButton<int>(
              key: ValueKey('edit-day-menu-${day.dayNum}'),
              tooltip: 'Day ${day.dayNum} 的操作',
              plain: true,
              enabled: enabled,
              items: [
                TpActionItem(
                  key: ValueKey('edit-delete-day-${day.dayNum}'),
                  value: day.id,
                  label: '刪除 Day ${day.dayNum}',
                  icon: CupertinoIcons.delete,
                  role: TpActionRole.destructive,
                ),
              ],
              onSelected: (_) => onDelete(day),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return TpFormSection(
      title: '天數',
      footer: days.isEmpty ? null : '共 ${days.length} 天',
      error: error,
      children: [
        TpFormRow(
          key: const ValueKey('edit-add-day-start'),
          label: '加到最前',
          role: TpFormRowRole.action,
          onTap: enabled ? onAddStart : null,
        ),
        if (mutating)
          Semantics(
            key: const ValueKey('edit-day-mutation-progress'),
            liveRegion: true,
            label: '正在更新行程日',
            excludeSemantics: true,
            child: TpFormRow(
              leading: TpActivityIndicator(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              label: '正在更新行程日…',
            ),
          ),
        if (days.isEmpty) const TpFormRow(label: '尚無日程資料'),
        for (var index = 0; index < days.length; index++) ...[
          _dayRow(days[index]),
          for (final missingDate in _missingDatesAfter(days, index))
            TpFormRow(
              label: '${formatMonthDayWeekday(missingDate)}沒有這一天',
              subtitle: '可以補回來',
              trailing: MergeSemantics(
                child: Semantics(
                  label: formatMonthDayWeekday(missingDate),
                  child: TpButton(
                    key: ValueKey('edit-create-missing-day-$missingDate'),
                    label: '補上',
                    size: TpButtonSize.inline,
                    role: TpButtonRole.secondary,
                    onPressed: enabled
                        ? () => onCreateMissingDay(missingDate)
                        : null,
                  ),
                ),
              ),
            ),
        ],
        TpFormRow(
          key: const ValueKey('edit-add-day-end'),
          label: '加到最後',
          role: TpFormRowRole.action,
          onTap: enabled ? onAddEnd : null,
        ),
      ],
    );
  }
}

class _DayBadge extends StatelessWidget {
  const _DayBadge(this.dayNum);

  final int dayNum;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: 'Day $dayNum',
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        padding: const EdgeInsets.all(TpSpacing.s1),
        decoration: BoxDecoration(
          color: theme.colorScheme.tintFill,
          borderRadius: BorderRadius.circular(TpRadius.md),
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Text(
            '$dayNum',
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.onPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

List<String> _missingDatesAfter(List<TripDay> days, int index) {
  if (index >= days.length - 1) return const [];
  final current = _parseIsoDate(days[index].date);
  final next = _parseIsoDate(days[index + 1].date);
  if (current == null || next == null) return const [];
  final result = <String>[];
  var cursor = current.add(const Duration(days: 1));
  while (cursor.isBefore(next)) {
    result.add(_formatIsoDate(cursor));
    cursor = cursor.add(const Duration(days: 1));
  }
  return result;
}

DateTime? _parseIsoDate(String? value) {
  if (value == null || value.length != 10) return null;
  final parts = value.split('-');
  if (parts.length != 3) return null;
  final year = int.tryParse(parts[0]);
  final month = int.tryParse(parts[1]);
  final day = int.tryParse(parts[2]);
  if (year == null || month == null || day == null) return null;
  try {
    final parsed = DateTime.utc(year, month, day);
    if (parsed.year != year || parsed.month != month || parsed.day != day) {
      return null;
    }
    return parsed;
  } on ArgumentError {
    return null;
  }
}

String _formatIsoDate(DateTime date) {
  final year = date.year.toString().padLeft(4, '0');
  final month = date.month.toString().padLeft(2, '0');
  final day = date.day.toString().padLeft(2, '0');
  return '$year-$month-$day';
}

/// 初始載入失敗:持續可見的錯誤頁與重試,不給可儲存的空表單(儲存會用空清單覆蓋真實資料)。
class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(TpSpacing.s6),
        child: Semantics(
          key: const ValueKey('edit-trip-load-error'),
          liveRegion: true,
          container: true,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('無法載入行程', style: theme.textTheme.titleMedium),
              const SizedBox(height: TpSpacing.s2),
              Text(
                '請檢查網路後再試一次。',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: TpSpacing.s4),
              FilledButton(onPressed: onRetry, child: const Text('重試')),
            ],
          ),
        ),
      ),
    );
  }
}

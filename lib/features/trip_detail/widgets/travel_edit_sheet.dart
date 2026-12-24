import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../api/api_client.dart' show isOfflineError;
import '../../../api/api_error.dart';
import '../../../api/providers.dart';
import '../../../app/adaptive.dart';
import '../../../app/app_form_page.dart';
import '../../../app/error_message.dart';
import '../../../models/entry.dart';
import '../../../models/segment.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_app_bar.dart' show closeAppRouteOrSheet;
import '../../../ui/tp_form.dart';
import '../entry_mutations.dart';
import '../trip_providers.dart';
import 'keep_my_version_confirm.dart';
import 'travel_pill.dart';

/// 開啟交通方式視窗：手機在底部，iPad 置中。
Future<void> showTravelEditSheet(
  BuildContext context, {
  required String tripId,
  TripSegment? segment,
  int? fromEntryId,
  int? toEntryId,
  Travel? travel,
  String? fromName,
  String? toName,
  String? statusLabel,
}) {
  // 建構子也守同一條不變式;這裡先擋,才會在呼叫點同步失敗,而不是 sheet
  // 已經開到一半才在 builder 裡炸。
  assert(
    segment != null || (fromEntryId != null && toEntryId != null),
    'Missing segment creation requires fromEntryId and toEntryId.',
  );
  return showAppTaskSheet<void>(
    context,
    builder: (_) => TravelEditSheet(
      tripId: tripId,
      segment: segment,
      fromEntryId: fromEntryId,
      toEntryId: toEntryId,
      travel: travel,
      fromName: fromName,
      toName: toName,
      statusLabel: statusLabel,
    ),
  );
}

/// 交通方式編輯：固定方式可自動估算並覆寫分鐘；「其他」需填名稱與 1–1440 分鐘。
/// 有 segment 時走 OCC PATCH；缺 segment row 時以 from/to entry pair 建立。
class TravelEditSheet extends ConsumerStatefulWidget {
  const TravelEditSheet({
    super.key,
    required this.tripId,
    this.segment,
    this.fromEntryId,
    this.toEntryId,
    this.travel,
    this.fromName,
    this.toName,
    this.statusLabel,
  }) : assert(
         segment != null || (fromEntryId != null && toEntryId != null),
         'Missing segment creation requires fromEntryId and toEntryId.',
       );

  final String tripId;
  final TripSegment? segment;
  final int? fromEntryId;
  final int? toEntryId;

  /// 缺 segment row 時的初始值來源(時間軸上停留點自帶的移動段資料)。
  final Travel? travel;

  final String? fromName;
  final String? toName;

  /// 時間軸上這一段的狀況（重算中、缺座標）；目前的方式沒有改時照樣說明。
  final String? statusLabel;

  @override
  ConsumerState<TravelEditSheet> createState() => _TravelEditSheetState();
}

/// 表單內容；拿來和打開時比較有沒有改過。
typedef _Choice = ({
  String? methodKey,
  bool noTravel,
  bool manual,
  String min,
  String otherName,
});

class _TravelEditSheetState extends ConsumerState<TravelEditSheet> {
  /// 還沒建立、時間軸也沒有資料時是 null：不替使用者預選。
  late String? _methodKey;
  late bool _noTravel;
  late bool _manual;
  late final TextEditingController _min;
  late final TextEditingController _other;
  late final _Choice _initial;
  bool _submitting = false;
  bool _saved = false;
  TripSegment? _refreshedSegment;
  int? _staleVersion;
  String? _errorMessage;
  bool _waitingForFresh = false;
  bool _needsConflictConfirmation = false;
  ProviderSubscription<AsyncValue<List<TripSegment>>>? _segmentSubscription;

  @override
  void initState() {
    super.initState();
    final segment = widget.segment;
    final travel = widget.travel;
    final submode = segment?.submode ?? travel?.submode;
    final min = segment?.min ?? travel?.min;
    _methodKey = segment == null && travel == null
        ? null
        : travelMethodKey(segment?.mode ?? travel?.type, submode);
    _noTravel = segment?.noTravel ?? travel?.sameplace ?? false;
    final manual = (segment?.source ?? travel?.source) == 'manual';
    _manual = manual && min != null && _automatic;
    final needsMin = _methodKey == 'other';
    _min = TextEditingController(
      text: _manual || needsMin ? min?.toString() ?? '' : '',
    );
    _other = TextEditingController(
      text: !needsMin
          ? ''
          : submode?.trim().isNotEmpty == true
          ? submode!.trim()
          : '大眾運輸',
    );
    _initial = _current;
    _min.addListener(_onTextChanged);
    _other.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _segmentSubscription?.close();
    _min.dispose();
    _other.dispose();
    super.dispose();
  }

  void _onTextChanged() => setState(() {});

  _Choice get _current => (
    methodKey: _methodKey,
    noTravel: _noTravel,
    manual: _manual,
    min: _min.text.trim(),
    otherName: _other.text.trim(),
  );

  bool get _automatic =>
      _methodKey != null && _optionFor(_methodKey!).automatic;

  bool get _needsMin => !_noTravel && _methodKey == 'other';

  int? get _validMin {
    final value = int.tryParse(_min.text.trim());
    return value != null && value >= 1 && value <= 1440 ? value : null;
  }

  bool get _complete {
    if (_noTravel) return true;
    if (_methodKey == null) return false;
    if (_needsMin && _other.text.trim().isEmpty) return false;
    return !_needsMin && !_manual || _validMin != null;
  }

  bool get _canSubmit => !_submitting && !_waitingForFresh && _complete;

  /// 換方式就清掉手動分鐘，避免鎖到新方式；選回打開時的那一種才還原。
  void _selectMethod(String key) {
    final back = key == _initial.methodKey;
    final same = key == _methodKey;
    setState(() {
      _noTravel = false;
      if (same) return;
      _methodKey = key;
      _manual = back && _initial.manual;
      _min.text = back ? _initial.min : '';
      _other.text = back ? _initial.otherName : '';
    });
  }

  void _setManual(bool on) => setState(() {
    _manual = on;
    if (!on) _min.clear();
  });

  void _refreshAfterConflict() {
    setState(() {
      _waitingForFresh = true;
      _errorMessage = '交通已被更新。你的修改已保留，正在載入最新設定。';
    });
    _segmentSubscription?.close();
    _segmentSubscription = ref.listenManual(
      tripSegmentsProvider(widget.tripId),
      (_, next) {
        if (!mounted || !_waitingForFresh) return;
        if (next.hasError) {
          setState(() {
            _errorMessage = '無法載入最新交通設定。你的修改已保留，請重試。';
          });
          return;
        }
        final segments = next.value;
        if (next.isLoading || segments == null) return;
        for (final segment in segments) {
          if (segment.id != widget.segment?.id ||
              segment.version <= _staleVersion!) {
            continue;
          }
          setState(() {
            _refreshedSegment = segment;
            _waitingForFresh = false;
            _needsConflictConfirmation = true;
            _errorMessage = '已載入最新交通設定。你的修改已保留；再次儲存前請確認是否覆蓋對方版本。';
          });
          return;
        }
        setState(() {
          _errorMessage = '無法確認最新交通設定。你的修改已保留，請重試。';
        });
      },
    );
    ref.invalidate(tripSegmentsProvider(widget.tripId));
  }

  Future<void> _save() async {
    if (!_canSubmit) return;
    if (_needsConflictConfirmation) {
      final overwrite = await confirmKeepMyVersion(context, what: '交通設定');
      if (!mounted || !overwrite || _submitting) return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final segment = _refreshedSegment ?? widget.segment;
    final min = _manual || _needsMin ? _validMin : null;
    final option = _methodKey == null ? null : _optionFor(_methodKey!);
    final submode = _needsMin ? _other.text.trim() : option?.submode;
    setState(() {
      _submitting = true;
      _errorMessage = null;
    });
    final repo = ref.read(tripRepositoryProvider);
    final mutations = ref.read(entryMutationsProvider(widget.tripId).notifier);
    try {
      if (segment != null) {
        await repo.updateSegment(
          tripId: widget.tripId,
          segmentId: segment.id,
          mode: _noTravel ? null : option!.mode,
          submode: _noTravel ? null : submode,
          clearSubmode: !_noTravel && submode == null,
          min: _noTravel ? null : min,
          noTravel: _noTravel,
          expectedVersion: segment.version,
        );
      } else {
        final fromEntryId = widget.fromEntryId;
        final toEntryId = widget.toEntryId;
        if (fromEntryId == null || toEntryId == null) {
          throw StateError('Missing segment endpoints.');
        }
        await repo.createSegment(
          tripId: widget.tripId,
          fromEntryId: fromEntryId,
          toEntryId: toEntryId,
          mode: _noTravel ? null : option!.mode,
          submode: _noTravel ? null : submode,
          min: _noTravel ? null : min,
          noTravel: _noTravel,
        );
      }
      await mutations.record(EntryMutation.segmentChanged);
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      setState(() {
        _saved = true;
        _submitting = false;
      });
      showAppNotice(context, '已更新交通');
      await WidgetsBinding.instance.endOfFrame;
      if (mounted) await closeAppRouteOrSheet(context);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() => _submitting = false);
      if (error is ApiError && error.status == 409 && segment != null) {
        _staleVersion = segment.version;
        _refreshAfterConflict();
        return;
      }
      setState(
        () => _errorMessage = '交通方式沒有存到，輸入的內容還在。${_failureReason(error)}',
      );
    }
  }

  String _failureReason(Exception error) =>
      error is DioException && isOfflineError(error)
      ? '目前無法連線，請檢查網路後再試。'
      : userFacingApiError(
          error is ApiError && error.status >= 500 ? Object() : error,
          fallback: '目前無法儲存，請稍後再試。',
        );

  /// 小字：距離與來源；沒有資料時說明狀況。
  String get _status {
    if (_noTravel) return '不計算路程';
    if (_methodKey == null) return '選好方式後會自動計算';
    if (_needsMin || _manual) {
      if (!_complete) {
        return _needsMin ? '填好名稱與分鐘後就能儲存' : '填好分鐘後就能儲存';
      }
      return [?_distanceText, '手動填寫'].join(' · ');
    }
    if (_methodKey != _initial.methodKey || _initial.manual) {
      return '儲存後會自動計算';
    }
    if (widget.statusLabel case final label?) return label;
    if (widget.segment?.isStale == true) return '計算中…';
    if (_storedMin == null && _distanceText == null) return '還沒有路程資料';
    return [?_distanceText, '自動計算'].join(' · ');
  }

  int? get _storedMin => widget.segment?.min ?? widget.travel?.min;

  /// 這段路的距離只對打開時的方式有效。
  String? get _distanceText {
    if (_methodKey != _initial.methodKey) return null;
    final meters = widget.segment?.distanceM ?? widget.travel?.distanceM;
    if (meters == null || meters <= 0) return null;
    if (meters < 1000) return '$meters m';
    final km = (meters / 1000).toStringAsFixed(1);
    return '${km.endsWith('.0') ? km.substring(0, km.length - 2) : km} km';
  }

  String get _minutesText {
    if (_noTravel || _methodKey == null) return '—';
    if (_needsMin || _manual) {
      return _validMin == null ? '—' : '$_validMin 分';
    }
    final stored =
        _methodKey == _initial.methodKey &&
        !_initial.manual &&
        widget.statusLabel == null &&
        widget.segment?.isStale != true;
    return stored && _storedMin != null ? '$_storedMin 分' : '—';
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = Theme.of(context).colorScheme.onSurface;
    return AppFormPage(
      title: '交通方式',
      action: AppFormAction(
        key: const ValueKey('travel-submit'),
        label: '儲存',
        busyLabel: '儲存中',
        onPressed: _canSubmit ? _save : null,
      ),
      hasChanges: !_saved && _current != _initial,
      busy: _submitting,
      error: _errorMessage,
      onRetry: _waitingForFresh
          ? _refreshAfterConflict
          : _canSubmit && !_needsConflictConfirmation
          ? _save
          : null,
      children: [
        TpFormSection(
          key: const ValueKey('travel-summary'),
          children: [_summary(context)],
        ),
        TpFormSection(
          title: '方式',
          children: [
            for (final option in travelMethodOptions)
              TpFormChoiceRow(
                key: ValueKey(
                  option.key == 'other'
                      ? 'travel-mode-transit'
                      : 'travel-mode-${option.key}',
                ),
                label: option.label,
                leading: TravelPill.iconFor(option.key, color: iconColor),
                selected: !_noTravel && _methodKey == option.key,
                onSelected: () => _selectMethod(option.key),
              ),
          ],
        ),
        if (_needsMin)
          TpFormSection(
            children: [
              TpFormInputRow(
                fieldKey: const ValueKey('travel-other-name'),
                controller: _other,
                label: '方式名稱',
                hint: '例如 渡輪',
                maxLength: 20,
                textInputAction: TextInputAction.next,
              ),
            ],
          ),
        if (!_noTravel && _methodKey != null) _minutes(),
        TpFormSection(
          children: [
            TpFormChoiceRow(
              key: const ValueKey('travel-mode-no-travel'),
              label: '不需計算路程',
              subtitle: '這一段不顯示交通時間',
              leading: Icon(
                CupertinoIcons.location_solid,
                size: 24,
                color: iconColor,
              ),
              selected: _noTravel,
              onSelected: () => setState(() => _noTravel = true),
            ),
          ],
        ),
      ],
    );
  }

  Widget _summary(BuildContext context) {
    final theme = Theme.of(context);
    final large = isLargeTextScale(context);
    final from = widget.fromName?.trim() ?? '';
    final to = widget.toName?.trim() ?? '';
    return Semantics(
      container: true,
      liveRegion: true,
      child: MergeSemantics(
        child: TpFormRowLayout(
          label: from.isEmpty || to.isEmpty ? '這一段路程' : '$from → $to',
          subtitle: _status,
          emphasized: true,
          value: large ? _minutesText : null,
          trailing: large
              ? null
              : Text(
                  _minutesText,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
        ),
      ),
    );
  }

  Widget _minutes() {
    final invalid = _min.text.trim().isNotEmpty && _validMin == null;
    return TpFormSection(
      title: '時間',
      error: invalid ? '請填 1 到 1440 的整數。' : null,
      footer: invalid
          ? null
          : _needsMin
          ? '這個方式要自己填分鐘。'
          : _manual
          ? '填了之後不會再自動更新。'
          : null,
      children: [
        if (!_needsMin)
          SwitchListTile.adaptive(
            key: const ValueKey('travel-manual'),
            title: const Text('手動填分鐘'),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: TpSpacing.s4,
            ),
            materialTapTargetSize: MaterialTapTargetSize.padded,
            value: _manual,
            onChanged: _setManual,
          ),
        if (_needsMin || _manual)
          TpFormInputRow(
            fieldKey: const ValueKey('travel-min'),
            controller: _min,
            label: '分鐘',
            hint: '例如 30',
            keyboardType: TextInputType.number,
            maxLength: 4,
          ),
        if (_manual && _initial.manual && _methodKey == _initial.methodKey)
          TpFormRow(
            key: const ValueKey('travel-restore-auto'),
            label: '恢復自動計算',
            role: TpFormRowRole.action,
            onTap: () => _setManual(false),
          ),
      ],
    );
  }
}

TravelMethodOption _optionFor(String key) =>
    travelMethodOptions.firstWhere((option) => option.key == key);

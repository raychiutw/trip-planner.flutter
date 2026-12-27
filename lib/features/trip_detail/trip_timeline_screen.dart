import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_error.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../app/irreversible_action.dart';
import '../../app/right_pane.dart';
import '../../app/trip_pane_link.dart';
import '../../models/day.dart';
import '../../models/entry.dart';
import '../../models/poi_type.dart';
import '../../models/segment.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_horizontal_selector.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/swipe_to_delete.dart';
import '../trips/current_trip_provider.dart';
import '../trips/trip_title_button.dart';
import '../../app/my_trips.dart';
import '../trips/audit/trip_audit_screen.dart';
import '../trips/edit/edit_trip_screen.dart';
import '../trips/share/share_screen.dart';
import '../trips/trip_archive.dart';
import '../trips/trip_download.dart';
import '../trips/trip_menu.dart';
import 'selected_day_provider.dart';
import 'trip_days_lookup.dart';
import 'entry_action_route_screen.dart';
import 'entry_edit_route_screen.dart';
import 'entry_mutations.dart';
import 'entry_place_picker_screen.dart';
import 'entry_poi_screen.dart';
import 'trip_providers.dart';
import 'unsaved_inline_edits.dart';
import 'widgets/day_card.dart';
import 'widgets/entry_edit_sheet.dart';
import 'widgets/entry_map_links.dart';
import 'widgets/inline_entry_editors.dart';
import 'widgets/note_link_text.dart';
import 'widgets/reorderable_row.dart';
import 'widgets/timeline_entry_tile.dart';
import 'widgets/travel_edit_sheet.dart';
import 'widgets/travel_pill.dart';
import 'widgets/trip_hero.dart';
import '../../models/display_format.dart';
import '../../ui/tp_button.dart';

enum _EntryMoreAction {
  openMap,
  edit,
  editNote,
  changePoi,
  reorder,
  moveUp,
  moveDown,
  move,
  copy,
  delete,
}

/// 行程時間軸畫面：浮動 header（可切換行程／地圖 + 功能選單）→ 日期選擇器 →
/// 逐日 section（day header → timeline rail + travel pill）。
class TripTimelineScreen extends ConsumerStatefulWidget {
  const TripTimelineScreen({
    super.key,
    required this.tripId,
    this.initialEntryId,
    this.initialDayNum,
    this.paneRequest,
    this.startSorting = false,
  });

  final String tripId;

  /// 初始聚焦的停留點 id，用於 `/trip/:tripId/stop/:entryId` deep link。
  final int? initialEntryId;

  /// 初始聚焦的天數，用於 `/trips/:tripId?day=N` deep link。
  final int? initialDayNum;

  /// 網址指定要開在右欄的工作；開啟後就從網址拿掉。
  final TripPaneRequest? paneRequest;

  /// 網址指定一開啟就調整順序；開始後就從網址拿掉。
  final bool startSorting;

  @override
  ConsumerState<TripTimelineScreen> createState() => _TripTimelineScreenState();
}

class _TripTimelineScreenState extends ConsumerState<TripTimelineScreen>
    implements AppRightPaneGuard {
  int? _activeDayNum;
  int? _bodyStartDayNum;
  SelectedDay? _lastObservedShared;
  TripDaysIndex? _lastIndex;
  String? _editingTripId;
  final _inlineEdit = InlineEditController();
  AppRightPaneController? _shell;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shell = AppRightPaneScope.maybeOf(context)?.controller;
    if (identical(shell, _shell)) return;
    _shell?.unregisterMainGuard(this);
    _shell = shell?..registerMainGuard(this);
  }

  /// 還能儲存的內容離開後會自己存；已經不能存的才要先問。
  @override
  Future<bool> confirmLeave() async =>
      !mounted || !_inlineEdit.isReadOnly || await _finishInlineEdit();

  @override
  void dispose() {
    _shell?.unregisterMainGuard(this);
    _inlineEdit.dispose();
    super.dispose();
  }

  /// 就地編輯的內容先存好；存不了時問過才離開。
  Future<bool> _finishInlineEdit() async {
    if (!_inlineEdit.isActive || await _inlineEdit.close()) return true;
    if (!mounted) return false;
    final discard = await showAppDiscardConfirm(
      context,
      reason: _inlineEdit.isReadOnly ? '你沒有編輯這趟行程的權限，無法儲存。' : null,
      copyText: _inlineEdit.isReadOnly ? _inlineEdit.copyableText : null,
    );
    if (discard) _inlineEdit.discard();
    return discard;
  }

  Future<bool> _confirmLeaveTrip() async {
    if (!await _finishInlineEdit() || !mounted) return false;
    return AppRightPane.confirmClose(context);
  }

  Future<void> _startReordering() async {
    final tripId = widget.tripId;
    if (!await _finishInlineEdit()) return;
    if (mounted && widget.tripId == tripId) {
      setState(() => _editingTripId = tripId);
    }
  }

  /// 系統返回時還有未存內容：先存再退；右欄開著就只處理右欄。
  Future<void> _handleBlockedPop() async {
    if (!_inlineEdit.hasChanges ||
        (AppRightPaneScope.maybeOf(context)?.controller.isOpen ?? false)) {
      return;
    }
    if (!await _finishInlineEdit() || !mounted) return;
    await WidgetsBinding.instance.endOfFrame;
    if (mounted) await Navigator.of(context).maybePop();
  }

  @override
  void initState() {
    super.initState();
    _lastObservedShared = ref.read(selectedDayProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          ref.read(currentTripIdProvider.notifier).select(widget.tripId),
        );
        unawaited(_openRequestedPane());
        _startRequestedSorting();
      }
    });
  }

  void _startRequestedSorting() {
    if (!widget.startSorting) return;
    GoRouter.of(context).go(withoutTripPane(GoRouterState.of(context).uri));
    unawaited(_startReordering());
  }

  Future<void> _openRequestedPane() async {
    final request = widget.paneRequest;
    if (request == null) return;
    final tripId = widget.tripId;
    final entryId = request.entryId;
    final router = GoRouter.of(context);
    router.go(withoutTripPane(GoRouterState.of(context).uri));
    final opened = await AppRightPane.open(
      context,
      id: switch (request.task) {
        TripPaneTask.share => ('share', tripId),
        final task => ('entry-${task.name}', tripId, entryId!),
      },
      builder: (_) => switch (request.task) {
        TripPaneTask.share => ShareScreen(tripId: tripId),
        TripPaneTask.edit => EntryEditRouteScreen(
          tripId: tripId,
          entryId: entryId!,
        ),
        TripPaneTask.pois => EntryPoiScreen(tripId: tripId, entryId: entryId!),
        TripPaneTask.move => EntryActionRouteScreen(
          tripId: tripId,
          entryId: entryId!,
          action: EntryRouteAction.move,
        ),
        TripPaneTask.copy => EntryActionRouteScreen(
          tripId: tripId,
          entryId: entryId!,
          action: EntryRouteAction.copy,
        ),
      },
    );
    if (opened) return;
    unawaited(
      router.push(
        tripPaneFullPageLocation(tripId, request),
        extra: tripPaneFullPage,
      ),
    );
  }

  @override
  void didUpdateWidget(covariant TripTimelineScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.initialDayNum != widget.initialDayNum ||
        oldWidget.initialEntryId != widget.initialEntryId) {
      _activeDayNum = null;
      _bodyStartDayNum = null;
      _lastIndex = null;
      _lastObservedShared = ref.read(selectedDayProvider);
    }
    if (widget.paneRequest != null &&
        oldWidget.paneRequest != widget.paneRequest) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_openRequestedPane());
      });
    }
    if (widget.startSorting && !oldWidget.startSorting) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _startRequestedSorting();
      });
    }
    if (oldWidget.tripId != widget.tripId) {
      _editingTripId = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _inlineEdit.isActive) _inlineEdit.discard();
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(
            ref.read(currentTripIdProvider.notifier).select(widget.tripId),
          );
        }
      });
    }
  }

  void _publishSelectedDay(int dayNum) {
    final selection = SelectedTripDay(tripId: widget.tripId, dayNum: dayNum);
    if (TickerMode.valuesOf(context).enabled) _lastObservedShared = selection;
    ref.read(selectedDayProvider.notifier).publish(context, selection);
  }

  void _pushSubpage(String location, {Object? extra}) {
    unawaited(context.push<void>(location, extra: extra));
  }

  Future<void> _openInRightPane(
    Object id,
    Widget screen, {
    required String fallback,
  }) async {
    final opened = await AppRightPane.open(
      context,
      id: id,
      builder: (_) => screen,
    );
    if (!opened && mounted) _pushSubpage(fallback, extra: tripPaneFullPage);
  }

  Future<void> _followSharedTrip(String location) async {
    final canLeave = await _confirmLeaveTrip();
    if (!mounted) return;
    if (canLeave) {
      GoRouter.maybeOf(context)?.go(location);
    } else {
      unawaited(ref.read(currentTripIdProvider.notifier).select(widget.tripId));
    }
  }

  void _handleTripAction(
    TripMenuAction action,
    String tripId, {
    required String title,
    required bool archived,
  }) {
    final tripPath = '/trips/${Uri.encodeComponent(tripId)}';
    switch (action) {
      case TripMenuAction.reorder:
        unawaited(_startReordering());
      case TripMenuAction.notes:
        _pushSubpage('$tripPath/notes');
      case TripMenuAction.edit:
        unawaited(
          showAppTaskSheet<void>(
            context,
            builder: (_) => EditTripScreen(tripId: tripId),
          ),
        );
      case TripMenuAction.print:
        _pushSubpage('$tripPath/print');
      case TripMenuAction.audit:
        unawaited(
          _openInRightPane(
            ('audit', tripId),
            TripAuditScreen(tripId: tripId),
            fallback: '$tripPath/audit',
          ),
        );
      case TripMenuAction.share:
        unawaited(
          _openInRightPane(
            ('share', tripId),
            ShareScreen(tripId: tripId),
            fallback: '/share-trip/$tripId',
          ),
        );
      case TripMenuAction.collab:
        _pushSubpage('/collab/$tripId');
      case TripMenuAction.health:
        _pushSubpage('$tripPath/health');
      case TripMenuAction.pdf:
      case TripMenuAction.exportJson:
        unawaited(
          downloadTrip(
            context,
            ref,
            tripId: tripId,
            format: action == TripMenuAction.pdf
                ? TripDownloadFormat.pdf
                : TripDownloadFormat.json,
          ),
        );
      case TripMenuAction.delete:
        break;
      case TripMenuAction.archive:
        // 詳情保持開啟：只刷新清單，不導航。
        unawaited(
          confirmAndSetTripArchived(
            context,
            ref,
            tripId: tripId,
            title: title,
            archived: archived,
            onChanged: () => ref.invalidate(myTripsProvider),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    Widget initiallyBelowHeader(Widget child) => Padding(
      padding: EdgeInsets.only(top: TpRootGeometry.initialContentTop(context)),
      child: child,
    );

    final trips = switch (ref.watch(myTripsProvider)) {
      AsyncData(:final value) => value,
      _ => const <TripSummary>[],
    };
    final isActiveBranch = TickerMode.valuesOf(context).enabled;
    final shared = ref.watch(selectedDayProvider);
    final selectedAsync = isActiveBranch
        ? ref.watch(currentTripIdProvider)
        : ref.read(currentTripIdProvider);
    final sharedTrip = trips
        .where((trip) => trip.tripId == selectedAsync.value)
        .firstOrNull;
    if (isActiveBranch &&
        !selectedAsync.isLoading &&
        sharedTrip != null &&
        sharedTrip.tripId != widget.tripId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final dayNum = _activeDayNum;
        unawaited(
          _followSharedTrip(
            '/trips/${Uri.encodeComponent(sharedTrip.tripId)}'
            '${dayNum == null ? '' : '?day=$dayNum'}',
          ),
        );
      });
    }
    final tripId = widget.tripId;
    final currentTrip = trips
        .where((trip) => trip.tripId == tripId)
        .firstOrNull;
    final canEdit = currentTrip?.canEdit ?? true;
    final menu = tripMenuContent(
      trip: currentTrip,
      currentUserId: ref.watch(authStateProvider).value?.id,
      keyOf: (name) => ValueKey('trip-action-$name'),
      downloading: ref.watch(tripDownloadingProvider),
    );
    final isEditing = canEdit && _editingTripId == tripId;
    final tripAsync = ref.watch(tripDetailProvider(tripId));
    final daysAsync = ref.watch(tripDaysIndexProvider(tripId));
    final index = switch (daysAsync) {
      AsyncData(:final value) => value,
      _ => _lastIndex,
    };
    if (index != null) {
      _lastIndex = index;
      _activeDayNum ??= ref
          .read(selectedDayProvider.notifier)
          .resolveInitial(
            tripId: tripId,
            index: index,
            routeDayNum: widget.initialDayNum,
            entryId: widget.initialEntryId,
          )
          .dayNumFor(tripId);
      _bodyStartDayNum ??= _activeDayNum;
      if (isActiveBranch && shared != _lastObservedShared) {
        _lastObservedShared = shared;
        final sharedDayNum = shared.dayNumFor(tripId);
        if (sharedDayNum != null &&
            index.days.any((day) => day.dayNum == sharedDayNum)) {
          _activeDayNum = sharedDayNum;
          _bodyStartDayNum = sharedDayNum;
        }
      }
    }
    final trip = tripAsync.value;
    final tripTitle = tripDisplayTitle(detail: trip, summary: currentTrip);
    final fallbackDayNum = index?.days.firstOrNull?.dayNum;

    Future<void> switchTrip(String selectedTripId) async {
      if (selectedTripId != tripId && !await _confirmLeaveTrip()) {
        return;
      }
      if (!context.mounted) return;
      unawaited(
        ref.read(currentTripIdProvider.notifier).select(selectedTripId),
      );
      final dayNum = _activeDayNum ?? fallbackDayNum;
      context.go(
        '/trips/${Uri.encodeComponent(selectedTripId)}'
        '${dayNum == null ? '' : '?day=$dayNum'}',
      );
    }

    Future<void> backToTrips() async {
      if (!await _confirmLeaveTrip()) return;
      if (context.mounted) context.go('/trips');
    }

    final layout = AppRightPaneScope.maybeOf(context)?.layout;
    final page = TpRootScaffold(
      header: TpRootHeaderConfig(
        leading: layout == AppPaneLayout.wide
            ? null
            : TpToolbarIconButton(
                key: const ValueKey('trip-timeline-back'),
                icon: CupertinoIcons.back,
                tooltip: '返回行程列表',
                onPressed: () => unawaited(backToTrips()),
              ),
        titleMode: isEditing
            ? TpRootTitleMode.inline
            : TpRootTitleMode.anchored,
        title: isEditing
            ? const Text('調整順序')
            : TripTitleButton(
                key: const ValueKey('trip-timeline-trip-picker'),
                currentTripId: tripId,
                currentTitle: tripTitle,
                trips: trips,
                onSelected: switchTrip,
              ),
        actions: [
          // 與 root tab「地圖」重複的 bar button 已移除，切換交由 tab 承擔；
          // 目前看的是第幾天改由共用選取日跨 tab 沿用。
          if (isEditing)
            TpToolbarConfirmButton(
              key: const ValueKey('tp-root-header-primary-action'),
              onPressed: () => setState(() => _editingTripId = null),
            )
          else
            TpMoreMenuButton<TripMenuAction>(
              key: const ValueKey('trip-actions-menu'),
              onSelected: (action) => _handleTripAction(
                action,
                tripId,
                title: tripTitle,
                archived: currentTrip?.isArchived ?? false,
              ),
              quickActions: menu.quickActions,
              items: menu.items,
            ),
        ],
      ),
      body: daysAsync.when(
        data: (index) => index.days.isEmpty
            ? initiallyBelowHeader(const _EmptyTimeline())
            : _TimelineBody(
                index: index,
                tripId: tripId,
                hero: TripHero(
                  tripId: tripId,
                  title: tripTitle,
                  trip: trip,
                  days: index.days,
                  titleTrailing: trips.length > 1
                      ? TripSwitchButton(
                          key: const ValueKey('trip-hero-switch'),
                          currentTripId: tripId,
                          currentTitle: tripTitle,
                          trips: trips,
                          onSelected: switchTrip,
                        )
                      : null,
                ),
                initialEntryId: tripId == widget.tripId
                    ? widget.initialEntryId
                    : null,
                initialDayNum: _bodyStartDayNum,
                canEdit: canEdit,
                inlineEdit: _inlineEdit,
                onFinishInlineEdit: _finishInlineEdit,
                isEditing: isEditing,
                onStartEditing: () => unawaited(_startReordering()),
                onActiveDayChanged: (dayNum) {
                  _activeDayNum = dayNum;
                  _bodyStartDayNum = dayNum;
                  _publishSelectedDay(dayNum);
                },
              ),
        loading: () => initiallyBelowHeader(const _TimelineSkeleton()),
        error: (error, stackTrace) => initiallyBelowHeader(
          _TimelineError(
            onRetry: () {
              ref.invalidate(tripDetailProvider(tripId));
              ref.invalidate(tripDaysProvider(tripId));
            },
          ),
        ),
      ),
    );
    return ListenableBuilder(
      listenable: _inlineEdit,
      builder: (context, child) => PopScope(
        canPop: !_inlineEdit.hasChanges,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) unawaited(_handleBlockedPop());
        },
        child: child!,
      ),
      child: page,
    );
  }
}

typedef _EntriesSnapshot = Map<int, List<TimelineEntry>>;

/// 日程主體：固定 DAY selector + 單一逐日 Sliver 捲動。
class _TimelineBody extends ConsumerStatefulWidget {
  const _TimelineBody({
    required this.index,
    required this.tripId,
    required this.hero,
    this.initialEntryId,
    this.initialDayNum,
    required this.canEdit,
    required this.inlineEdit,
    required this.onFinishInlineEdit,
    required this.isEditing,
    required this.onStartEditing,
    required this.onActiveDayChanged,
  });

  final TripDaysIndex index;
  List<TripDay> get days => index.days;
  final String tripId;
  final Widget hero;
  final int? initialEntryId;
  final int? initialDayNum;
  final bool canEdit;
  final InlineEditController inlineEdit;
  final Future<bool> Function() onFinishInlineEdit;
  final bool isEditing;
  final VoidCallback onStartEditing;
  final ValueChanged<int> onActiveDayChanged;

  @override
  ConsumerState<_TimelineBody> createState() => _TimelineBodyState();
}

class _TimelineBodyState extends ConsumerState<_TimelineBody> {
  Map<int, GlobalKey> _daySectionKeys = {};
  Map<int, GlobalKey> _entryKeys = {};

  /// 每個停留點一顆選單控制器：`⋯` 開完整選單，長按卡片從同一個位置開常用的幾項。
  Map<int, TpMoreMenuController> _entryMenuControllers = {};
  late _EntriesSnapshot _visibleEntriesByDayId;
  late int _activeDayNum;
  final _scrollController = ScrollController();
  final _selectorAnchorKey = GlobalKey();
  bool _daySyncScheduled = false;
  int? _programmaticDayNum;
  var _programmaticScrollGeneration = 0;
  final _expandedEntryIds = <int>{};
  final _savedEntries = <int, TimelineEntry>{};

  /// 正在向伺服器確認還在不在的停留點，以及已為它重新讀取過行程的。
  final _checkingEntryIds = <int>{};
  final _reloadedForEntryIds = <int>{};
  var _reorderSubmitting = false;
  final _settingMasterEntryIds = <int>{};
  Timer? _autoScrollTimer;
  var _autoScrollDelta = 0.0;

  @override
  void initState() {
    super.initState();
    _rebuildKeys();
    _visibleEntriesByDayId = _entriesFromDays(widget.days);
    _activeDayNum =
        _initialDayNum() ??
        (widget.days.isEmpty ? 1 : widget.days.first.dayNum);
    _notifyActiveDayAfterFrame();
    _scheduleInitialFocusScroll();
    widget.inlineEdit.addListener(_restoreUnsavedEdit);
    ref.listenManual(
      unsavedInlineEditsProvider,
      (_, _) => _restoreUnsavedEdit(),
    );
    _restoreUnsavedEdit();
  }

  /// 上次離開時沒存成的輸入：帶回編輯器，一次一個。
  void _restoreUnsavedEdit() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || widget.inlineEdit.isActive) return;
      final keys = ref
          .read(unsavedInlineEditsProvider)
          .keys
          .where((key) => key.tripId == widget.tripId)
          .toList();
      for (final key in keys) {
        if (_isAwaiting(key.entryId)) unawaited(_checkAwaited(key.entryId));
      }
      final key = keys.where((key) => !_isAwaiting(key.entryId)).firstOrNull;
      if (key == null) {
        return ref.read(unsavedInlineEditsProvider.notifier).remindNext();
      }
      final entryId = _savedAs(key.entryId)?.id ?? key.entryId;
      if (!_entryKeys.containsKey(entryId)) {
        return _dropEditOfRemovedEntry(key);
      }
      if (key.field == InlineEditField.note &&
          !_expandedEntryIds.contains(entryId)) {
        setState(() => _expandedEntryIds.add(entryId));
      }
      unawaited(widget.inlineEdit.open(entryId, key.field));
    });
  }

  /// 向伺服器確認離線新增的 [entryId] 還在不在：還在就重新讀取行程，
  /// 已被刪除就說明並讓使用者複製輸入；連不上時等下次讀取再確認。
  Future<void> _checkAwaited(int entryId) async {
    final tripId = widget.tripId;
    final repository = ref.read(tripRepositoryProvider);
    if (!_checkingEntryIds.add(entryId)) return;
    var isGone = false;
    try {
      await repository.fetchEntry(
        tripId: tripId,
        entryId: repository.currentId(entryId),
      );
      if (mounted && _reloadedForEntryIds.add(entryId)) {
        ref.invalidate(tripDaysProvider(tripId));
      }
    } on ApiError catch (error) {
      isGone = error.status == 404;
    } on Exception {
      return;
    } finally {
      _checkingEntryIds.remove(entryId);
    }
    if (!isGone || !mounted || widget.tripId != tripId) return;
    final kept = ref.read(unsavedInlineEditsProvider).keys;
    for (final key in [...kept]) {
      if (key.tripId == tripId && key.entryId == entryId) {
        _dropEditOfRemovedEntry(key);
      }
    }
  }

  /// [key] 的停留點已被刪除：不再留著輸入，說明原因並可複製備註。
  void _dropEditOfRemovedEntry(UnsavedInlineEditKey key) {
    final unsavedEdits = ref.read(unsavedInlineEditsProvider.notifier);
    final edit = ref.read(unsavedInlineEditsProvider)[key];
    if (edit == null) return;
    final draft = edit.draft;
    final note = draft.fields['note'] ?? draft.writtenFor?.draft.fields['note'];
    final place = draft.isForOtherPlace
        ? draft.writtenFor!.name
        : edit.placeName;
    final what = key.field == InlineEditField.note ? '備註' : '時間';
    unsavedEdits.remove(key);
    notifyLostEdit(
      unsavedEdits,
      Navigator.of(context, rootNavigator: true).context,
      '「${place ?? '停留點'}」的$what沒有存到。此停留點已被刪除',
      copyable: note?.value as String?,
      owner: unsavedEdits.owner,
    );
  }

  @override
  void didUpdateWidget(covariant _TimelineBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    final tripChanged = oldWidget.tripId != widget.tripId;
    final daysChanged = !identical(oldWidget.days, widget.days);
    if (daysChanged && !_reorderSubmitting) {
      _visibleEntriesByDayId = _keepNewerSaves(_entriesFromDays(widget.days));
      if (!tripChanged) {
        _followSavedEntries();
        _closeEditOfRemovedEntry();
      }
    }
    if (tripChanged) {
      _daySectionKeys = {};
      _entryKeys = {};
      _entryMenuControllers = {};
      _expandedEntryIds.clear();
      _savedEntries.clear();
      _reorderSubmitting = false;
      _settingMasterEntryIds.clear();
      _visibleEntriesByDayId = _entriesFromDays(widget.days);
      _rebuildKeys();
      _activeDayNum =
          _initialDayNum() ??
          (widget.days.isEmpty ? 1 : widget.days.first.dayNum);
      _notifyActiveDayAfterFrame();
      _scheduleInitialFocusScroll();
      _restoreUnsavedEdit();
      return;
    }
    if (!oldWidget.isEditing && widget.isEditing) {
      _expandedEntryIds.clear();
    }
    final entryFocusChanged = oldWidget.initialEntryId != widget.initialEntryId;
    final dayFocusChanged =
        oldWidget.initialDayNum != widget.initialDayNum &&
        _initialDayNum() != _activeDayNum;
    if (daysChanged || entryFocusChanged || dayFocusChanged) {
      _rebuildKeys();
      final previousActiveDayNum = _activeDayNum;
      final initialDayNum = _initialDayNum();
      if ((entryFocusChanged || dayFocusChanged) && initialDayNum != null) {
        _activeDayNum = initialDayNum;
      } else if (!widget.days.any((day) => day.dayNum == _activeDayNum)) {
        _activeDayNum = widget.days.isEmpty ? 1 : widget.days.first.dayNum;
      }
      if (_activeDayNum != previousActiveDayNum) {
        _notifyActiveDayAfterFrame();
      }
      if (entryFocusChanged || dayFocusChanged) {
        _scheduleInitialFocusScroll();
      }
    }
  }

  void _notifyActiveDayAfterFrame() {
    final activeDayNum = _activeDayNum;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _activeDayNum == activeDayNum) {
        widget.onActiveDayChanged(activeDayNum);
      }
    });
  }

  void _rebuildKeys() {
    final oldDayKeys = _daySectionKeys;
    final oldEntryKeys = _entryKeys;
    final oldEntryMenuControllers = _entryMenuControllers;
    _daySectionKeys = {
      for (final day in widget.days)
        day.dayNum: oldDayKeys[day.dayNum] ?? GlobalKey(),
    };
    _entryKeys = {
      for (final day in widget.days)
        for (final entry in day.timeline)
          entry.id: oldEntryKeys[entry.id] ?? GlobalKey(),
    };
    _entryMenuControllers = {
      for (final day in widget.days)
        for (final entry in day.timeline)
          entry.id: oldEntryMenuControllers[entry.id] ?? TpMoreMenuController(),
    };
  }

  _EntriesSnapshot _entriesFromDays(List<TripDay> days) => {
    for (final day in days) day.id: List<TimelineEntry>.of(day.timeline),
  };

  _EntriesSnapshot _snapshotEntries() => {
    for (final entry in _visibleEntriesByDayId.entries)
      entry.key: List<TimelineEntry>.of(entry.value),
  };

  void _restoreEntries(_EntriesSnapshot snapshot) {
    if (!mounted) return;
    setState(() => _visibleEntriesByDayId = snapshot);
  }

  /// 每張卡片各自獨立展開 —— 展開一張不收合其他張。
  Future<void> _toggleExpanded(int entryId) async {
    if (widget.inlineEdit.isEditing(entryId, InlineEditField.note) &&
        !await widget.inlineEdit.close()) {
      return;
    }
    if (!mounted) return;
    setState(() {
      if (!_expandedEntryIds.remove(entryId)) _expandedEntryIds.add(entryId);
    });
  }

  /// 晚到的讀取若比剛存好的版本舊，保留剛存好的內容與版本。
  _EntriesSnapshot _keepNewerSaves(_EntriesSnapshot loaded) {
    TimelineEntry newest(TimelineEntry entry) {
      final saved = _savedEntries[entry.id];
      if (saved == null) return entry;
      final kept = entry.keepingNewerOf(saved);
      if (identical(kept, entry)) _savedEntries.remove(entry.id);
      return kept;
    }

    return {
      for (final day in loaded.entries)
        day.key: [for (final entry in day.value) newest(entry)],
    };
  }

  /// 存檔成功後立刻換上新值；伺服器的內容隨後重新讀取。
  void _replaceEntry(TimelineEntry saved) {
    if (!mounted) return;
    TimelineEntry replace(TimelineEntry entry) {
      if (entry.id != saved.id) return entry;
      return _savedEntries[entry.id] = saved.keepingNewerOf(entry);
    }

    setState(() {
      _visibleEntriesByDayId = {
        for (final day in _visibleEntriesByDayId.entries)
          day.key: [for (final entry in day.value) replace(entry)],
      };
    });
  }

  /// 離線新增的 [entryId] 已存好、畫面也換成伺服器的編號時，回傳那個停留點。
  TimelineEntry? _savedAs(int entryId) {
    if (entryId >= 0) return null;
    final savedId = ref.read(tripRepositoryProvider).currentId(entryId);
    if (savedId == entryId) return null;
    return _visibleEntriesByDayId.values
        .expand((entries) => entries)
        .where((entry) => entry.id == savedId)
        .firstOrNull;
  }

  /// 離線新增的 [entryId] 已存好，但畫面收到的是存好之前讀的內容，還沒有那個停留點。
  bool _isAwaiting(int entryId) =>
      entryId < 0 &&
      ref.read(tripRepositoryProvider).currentId(entryId) != entryId &&
      _savedAs(entryId) == null &&
      !_visibleEntriesByDayId.values.any(
        (entries) => entries.any((entry) => entry.id == entryId),
      );

  /// 離線新增的停留點存好、編號換了：展開狀態與就地編輯跟著換。
  void _followSavedEntries() {
    final kept = ref.read(unsavedInlineEditsProvider).keys;
    if (kept.any(
      (key) =>
          key.tripId == widget.tripId &&
          (_savedAs(key.entryId) != null || _isAwaiting(key.entryId)),
    )) {
      _restoreUnsavedEdit();
    }
    for (final id in {?widget.inlineEdit.entryId, ..._expandedEntryIds}) {
      final entry = _savedAs(id);
      if (entry == null) continue;
      if (_expandedEntryIds.remove(id)) _expandedEntryIds.add(entry.id);
      widget.inlineEdit.follow(id, entry.id);
    }
  }

  /// 正在就地編輯的停留點被協作者刪除：說明輸入為什麼不見。
  void _closeEditOfRemovedEntry() {
    final entryId = widget.inlineEdit.entryId;
    if (entryId == null ||
        _visibleEntriesByDayId.values.any(
          (entries) => entries.any((entry) => entry.id == entryId),
        )) {
      return;
    }
    if (_isAwaiting(entryId)) {
      // 編輯器離開畫面時自己存或留住輸入，停留點出現後再交還。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) widget.inlineEdit.discard();
      });
      return;
    }
    final hadChanges = widget.inlineEdit.hasChanges;
    widget.inlineEdit.abandon();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.inlineEdit.discard();
      if (hadChanges) showAppError(context, '此停留點已被刪除，你的修改無法儲存');
    });
  }

  Future<void> _reorderEntry(
    _EntryDragData data,
    int targetDayId,
    int targetPosition, {
    bool checkSourceIndex = false,
  }) async {
    if (_reorderSubmitting) return;
    final tripId = widget.tripId;
    final days = widget.days;
    final repository = ref.read(tripRepositoryProvider);
    final before = _snapshotEntries();
    final outcome = planEntryReorder(
      before,
      entryId: data.entry.id,
      expectedSourceDayId: data.sourceDayId,
      expectedSourceIndex: checkSourceIndex ? data.sourceIndex : null,
      targetDayId: targetDayId,
      targetPosition: targetPosition,
    );
    final EntryReorderPlan plan;
    switch (outcome) {
      case EntryReorderRejected():
        if (mounted) showAppError(context, '行程內容已更新，請重新操作');
        return;
      case EntryReorderPlanned(plan: final planned):
        plan = planned;
    }
    final after = plan.entriesByDayId;
    if (_sameEntryOrder(before, after)) return;
    final affected = plan.affectedDayIds;
    setState(() {
      _visibleEntriesByDayId = after;
      _reorderSubmitting = true;
    });
    // notifier 活在 container 上;await 之後畫面可能已 unmount,那時不能再碰 ref。
    final mutations = ref.read(entryMutationsProvider(tripId).notifier);
    try {
      await repository.reorderEntries(tripId: tripId, updates: plan.updates);
      await mutations.record(
        EntryMutation.reordered,
        dayNums: [
          for (final day in days)
            if (affected.contains(day.id)) day.dayNum,
        ],
      );
    } on Exception {
      mutations.refreshAfter({TripChange.days});
      if (mounted) {
        if (widget.tripId == tripId) {
          _restoreEntries(before);
          showAppError(context, '排序失敗，已還原原本順序');
        }
      }
    } finally {
      if (mounted && widget.tripId == tripId) {
        setState(() => _reorderSubmitting = false);
      }
    }
  }

  Future<void> _changeEntryDay(
    TimelineEntry entry,
    EntryRouteAction action,
  ) async {
    final tripId = widget.tripId;
    Widget screen(BuildContext _) => EntryActionRouteScreen(
      tripId: tripId,
      entryId: entry.id,
      action: action,
    );
    final opened = await AppRightPane.open(
      context,
      id: ('entry-${action.name}', tripId, entry.id),
      builder: screen,
    );
    if (!opened && mounted) {
      await showAppTaskSheet<void>(context, builder: screen);
    }
  }

  Future<void> _setMaster(
    TimelineEntry entry,
    EntryPoiInfo alternate,
    int dayNum,
  ) async {
    if (widget.inlineEdit.isEditing(entry.id, InlineEditField.note) &&
        !await widget.inlineEdit.close()) {
      return;
    }
    if (!mounted || !_settingMasterEntryIds.add(entry.id)) return;
    final tripId = widget.tripId;
    setState(() {});
    try {
      await ref
          .read(entryMutationsProvider(tripId).notifier)
          .setMaster(
            context,
            entry: entry,
            alternate: alternate,
            sameDayEntries: _visibleEntriesByDayId.values.firstWhere(
              (entries) => entries.any((e) => e.id == entry.id),
              orElse: () => const <TimelineEntry>[],
            ),
            dayNum: dayNum,
          );
    } finally {
      _settingMasterEntryIds.remove(entry.id);
      if (mounted && widget.tripId == tripId) setState(() {});
    }
  }

  void _autoScroll(DragUpdateDetails details) {
    if (!_scrollController.hasClients) return;
    final height = MediaQuery.sizeOf(context).height;
    var delta = 0.0;
    if (details.globalPosition.dy < TpRootGeometry.headerBottom(context) + 80) {
      delta = -16;
    } else if (details.globalPosition.dy >
        height - TpRootTabGeometry.clearance(context) - 80) {
      delta = 16;
    }
    if (delta == 0) {
      _stopAutoScroll();
      return;
    }
    _autoScrollDelta = delta;
    _autoScrollTimer ??= Timer.periodic(
      const Duration(milliseconds: 50),
      (_) => _autoScrollTick(),
    );
  }

  void _autoScrollTick() {
    if (!mounted || !_scrollController.hasClients) {
      _stopAutoScroll();
      return;
    }
    final position = _scrollController.position;
    final target = (position.pixels + _autoScrollDelta)
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    if (target == position.pixels) {
      _stopAutoScroll();
      return;
    }
    _scrollController.jumpTo(target);
  }

  void _stopAutoScroll() {
    _autoScrollTimer?.cancel();
    _autoScrollTimer = null;
    _autoScrollDelta = 0;
  }

  int? _initialDayNum() {
    final dayNum = widget.initialDayNum;
    if (dayNum != null && widget.days.any((day) => day.dayNum == dayNum)) {
      return dayNum;
    }
    final entryId = widget.initialEntryId;
    return entryId == null ? null : widget.index.dayNumContaining(entryId);
  }

  void _scheduleInitialFocusScroll() {
    final entryId = widget.initialEntryId;
    final routeDayNum = widget.initialDayNum;
    final dayNum =
        routeDayNum != null &&
            widget.days.any((day) => day.dayNum == routeDayNum)
        ? routeDayNum
        : null;
    final focusEntryId = dayNum == null ? entryId : null;
    if (focusEntryId == null && dayNum == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (focusEntryId == null && dayNum == widget.days.first.dayNum) {
        if (!_scrollController.hasClients) return;
        final position = _scrollController.position;
        if (position.pixels == position.minScrollExtent) return;
        final duration = TpMotion.resolve(context, TpMotion.normal);
        if (duration == Duration.zero) {
          _scrollController.jumpTo(position.minScrollExtent);
        } else {
          unawaited(
            _scrollController.animateTo(
              position.minScrollExtent,
              duration: duration,
              curve: TpMotion.appleEase,
            ),
          );
        }
        return;
      }
      final targetContext = focusEntryId != null
          ? _entryKeys[focusEntryId]?.currentContext
          : _daySectionKeys[dayNum]?.currentContext;
      if (targetContext == null) return;
      final renderObject = targetContext.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      Scrollable.ensureVisible(
        targetContext,
        duration: TpMotion.resolve(context, TpMotion.normal),
        curve: TpMotion.appleEase,
      );
    });
  }

  bool _handleTimelineScroll(ScrollNotification notification) {
    if (notification.depth != 0 || _programmaticDayNum != null) return false;
    if (_daySyncScheduled) return false;
    _daySyncScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _daySyncScheduled = false;
      if (mounted && _programmaticDayNum == null) {
        _syncActiveDayFromViewport();
      }
    });
    return false;
  }

  void _syncActiveDayFromViewport() {
    final selectorBox =
        _selectorAnchorKey.currentContext?.findRenderObject() as RenderBox?;
    if (selectorBox == null || !selectorBox.hasSize || widget.days.isEmpty) {
      return;
    }
    final activationY = selectorBox
        .localToGlobal(Offset(0, selectorBox.size.height))
        .dy;
    final position = _scrollController.position;
    var next = widget.days.first.dayNum;
    if (position.pixels > position.minScrollExtent + 1 &&
        position.extentAfter <= 1) {
      next = widget.days.last.dayNum;
    } else {
      for (final day in widget.days) {
        final box = _daySectionKeys[day.dayNum]?.currentContext
            ?.findRenderObject();
        if (box is! RenderBox || !box.hasSize) continue;
        if (box.localToGlobal(Offset.zero).dy <= activationY + 1) {
          next = day.dayNum;
        } else {
          break;
        }
      }
    }
    if (next != _activeDayNum) {
      setState(() => _activeDayNum = next);
      widget.onActiveDayChanged(next);
    }
  }

  Future<void> _scrollToDay(int dayNum) async {
    final targetContext = _daySectionKeys[dayNum]?.currentContext;
    if (targetContext == null || !_scrollController.hasClients) return;
    final object = targetContext.findRenderObject();
    if (object == null) return;
    final viewport = RenderAbstractViewport.of(object);
    final reveal = viewport.getOffsetToReveal(object, 0).offset;
    final position = _scrollController.position;
    final target = reveal
        .clamp(position.minScrollExtent, position.maxScrollExtent)
        .toDouble();
    final generation = ++_programmaticScrollGeneration;
    _programmaticDayNum = dayNum;
    setState(() => _activeDayNum = dayNum);
    widget.onActiveDayChanged(dayNum);
    final duration = TpMotion.resolve(targetContext, TpMotion.normal);
    if (duration == Duration.zero) {
      _scrollController.jumpTo(target);
    } else {
      await _scrollController.animateTo(
        target,
        duration: duration,
        curve: TpMotion.appleEase,
      );
    }
    if (!mounted || generation != _programmaticScrollGeneration) return;
    _programmaticDayNum = null;
  }

  @override
  void dispose() {
    widget.inlineEdit.removeListener(_restoreUnsavedEdit);
    _stopAutoScroll();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: _handleTimelineScroll,
      child: LayoutBuilder(
        builder: (context, constraints) => CustomScrollView(
          key: const ValueKey('trip-timeline-scroll'),
          controller: _scrollController,
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverPersistentHeader(
              pinned: true,
              delegate: _TopInsetDelegate(_selectorTop(context)),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                0,
                TpSpacing.s4,
                TpSpacing.s4,
              ),
              sliver: SliverToBoxAdapter(child: widget.hero),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _DaySelectorHeaderDelegate(
                extent: _selectorExtent(context),
                topInset: _selectorTop(context),
                featherExtent: _selectorGap,
                child: KeyedSubtree(
                  key: _selectorAnchorKey,
                  child: _buildDaySelector(context),
                ),
              ),
            ),
            for (final day in widget.days)
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
                sliver: SliverToBoxAdapter(
                  child: KeyedSubtree(
                    key: ValueKey('day-section-${day.dayNum}'),
                    child: _DaySection(
                      key: _daySectionKeys[day.dayNum],
                      day: day,
                      dayCount: widget.days.length,
                      timeline:
                          _visibleEntriesByDayId[day.id] ??
                          const <TimelineEntry>[],
                      tripId: widget.tripId,
                      availableWidth: constraints.maxWidth,
                      entryKeys: _entryKeys,
                      entryMenuControllers: _entryMenuControllers,
                      focusedEntryId: widget.initialEntryId,
                      canEdit: widget.canEdit,
                      inlineEdit: widget.inlineEdit,
                      onFinishInlineEdit: widget.onFinishInlineEdit,
                      onEntrySaved: _replaceEntry,
                      isEditing: widget.isEditing,
                      reorderSubmitting: _reorderSubmitting,
                      expandedEntryIds: _expandedEntryIds,
                      settingMasterEntryIds: _settingMasterEntryIds,
                      onToggleExpanded: _toggleExpanded,
                      onStartEditing: widget.onStartEditing,
                      onReorder: _reorderEntry,
                      onChangeDay: _changeEntryDay,
                      onDragUpdate: _autoScroll,
                      onDragStopped: _stopAutoScroll,
                      onSetMaster: _setMaster,
                    ),
                  ),
                ),
              ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: TpRootTabGeometry.clearance(context) + TpSpacing.s4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDaySelector(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TpSpacing.s3,
        0,
        TpSpacing.s3,
        _selectorGap,
      ),
      child: TpHorizontalSelector<int>(
        semanticLabel: '行程日期',
        key: const ValueKey('trip-timeline-view-day-selector'),
        value: _activeDayNum,
        options: [
          for (final day in widget.days)
            TpScopeOption(
              value: day.dayNum,
              label: dayLabel(day.dayNum),
              semanticsLabel: '第 ${day.dayNum} 天，共 ${widget.days.length} 天',
              key: ValueKey('day-pill-${day.dayNum}'),
            ),
        ],
        onSelected: (value) {
          HapticFeedback.selectionClick();
          unawaited(_scrollToDay(value));
        },
      ),
    );
  }

  double _selectorTop(BuildContext context) =>
      TpRootGeometry.headerBottom(context) + TpSpacing.s2;

  /// 選擇器與下方第一個 Day 標題之間的留白。
  static const _selectorGap = TpSpacing.s4;

  double _selectorExtent(BuildContext context) =>
      TpHorizontalSelector.preferredHeight(context) + _selectorGap;
}

class _TopInsetDelegate extends SliverPersistentHeaderDelegate {
  const _TopInsetDelegate(this.extent);

  final double extent;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => const SizedBox.expand();

  @override
  bool shouldRebuild(covariant _TopInsetDelegate oldDelegate) =>
      oldDelegate.extent != extent;
}

class _DaySelectorHeaderDelegate extends SliverPersistentHeaderDelegate {
  const _DaySelectorHeaderDelegate({
    required this.extent,
    required this.topInset,
    required this.featherExtent,
    required this.child,
  });

  final double extent;
  final double topInset;
  final double featherExtent;
  final Widget child;

  @override
  double get minExtent => extent;

  @override
  double get maxExtent => extent;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Stack(
      fit: StackFit.expand,
      clipBehavior: Clip.none,
      children: [
        if (overlapsContent)
          Positioned(
            top: -topInset,
            left: 0,
            right: 0,
            height: topInset + extent,
            child: TpRootPinnedAccessoryBand(
              key: const ValueKey('trip-timeline-day-selector-band'),
              accessoryBottom: topInset + extent - featherExtent,
              featherExtent: featherExtent,
            ),
          ),
        Positioned.fill(child: child),
      ],
    );
  }

  @override
  bool shouldRebuild(covariant _DaySelectorHeaderDelegate oldDelegate) {
    return oldDelegate.extent != extent ||
        oldDelegate.topInset != topInset ||
        oldDelegate.featherExtent != featherExtent ||
        oldDelegate.child != child;
  }
}

/// 單日 section：day header → entries（拖曳排序 + 左滑刪除 + 點擊編輯）→ 新增鈕。
class _DaySection extends ConsumerWidget {
  const _DaySection({
    super.key,
    required this.tripId,
    required this.day,
    required this.dayCount,
    required this.timeline,
    required this.availableWidth,
    required this.entryKeys,
    required this.entryMenuControllers,
    this.focusedEntryId,
    required this.canEdit,
    required this.inlineEdit,
    required this.onFinishInlineEdit,
    required this.onEntrySaved,
    required this.isEditing,
    required this.reorderSubmitting,
    required this.expandedEntryIds,
    required this.settingMasterEntryIds,
    required this.onToggleExpanded,
    required this.onStartEditing,
    required this.onReorder,
    required this.onChangeDay,
    required this.onDragUpdate,
    required this.onDragStopped,
    required this.onSetMaster,
  });

  final String tripId;
  final TripDay day;
  final int dayCount;
  final List<TimelineEntry> timeline;
  final double availableWidth;
  final Map<int, GlobalKey> entryKeys;
  final Map<int, TpMoreMenuController> entryMenuControllers;
  final int? focusedEntryId;
  final bool canEdit;
  final InlineEditController inlineEdit;
  final Future<bool> Function() onFinishInlineEdit;
  final ValueChanged<TimelineEntry> onEntrySaved;
  final bool isEditing;
  final bool reorderSubmitting;
  final Set<int> expandedEntryIds;
  final Set<int> settingMasterEntryIds;
  final ValueChanged<int> onToggleExpanded;
  final VoidCallback onStartEditing;
  final Future<void> Function(
    _EntryDragData data,
    int targetDayId,
    int targetPosition, {
    bool checkSourceIndex,
  })
  onReorder;
  final Future<void> Function(TimelineEntry entry, EntryRouteAction action)
  onChangeDay;
  final ValueChanged<DragUpdateDetails> onDragUpdate;
  final VoidCallback onDragStopped;
  final Future<void> Function(
    TimelineEntry entry,
    EntryPoiInfo alternate,
    int dayNum,
  )
  onSetMaster;

  /// 同一個刪除同時掛在選單與右滑上，確認界面依 [source] 分流。
  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry, {
    required TpDestructiveConfirmSource source,
  }) {
    final repository = ref.read(tripRepositoryProvider);
    final mutations = ref.read(entryMutationsProvider(tripId).notifier);
    return confirmAndDelete(
      context,
      source: source,
      title: '刪除停留點',
      message: '刪除「${entry.title}」後，相關交通時間將重新計算。此動作無法復原。',
      delete: () async {
        await repository.deleteEntry(tripId: tripId, entryId: entry.id);
        await mutations.record(EntryMutation.deleted, dayNum: day.dayNum);
      },
    );
  }

  /// Drop target 的縫隙索引只在此轉為「移動後的位置」。
  Future<void> _acceptDrop(_EntryDragData data, int targetDayId, int slot) =>
      onReorder(
        data,
        targetDayId,
        targetDayId == data.sourceDayId && slot > data.sourceIndex
            ? slot - 1
            : slot,
        checkSourceIndex: true,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final segmentsAsync = ref.watch(tripSegmentsProvider(tripId));
    final segments = switch (segmentsAsync) {
      AsyncData(:final value) => value,
      _ => const <TripSegment>[],
    };
    final segmentsReady = segmentsAsync is AsyncData<List<TripSegment>>;
    final canRecompute =
        ref
            .watch(myTripsProvider)
            .value
            ?.any((trip) => trip.tripId == tripId && trip.canEdit) ??
        false;
    if (segmentsReady && canRecompute) {
      _requestMissingSegmentRecompute(ref, timeline, segments);
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DayCard(day: day, segments: segments),
        const SizedBox(height: TpSpacing.s3),
        if (isEditing) ...[
          for (var index = 0; index < timeline.length; index++) ...[
            _EntryDropTarget(
              targetDayId: day.id,
              targetIndex: index,
              onAccept: _acceptDrop,
            ),
            _buildEntryRow(
              context,
              ref,
              index,
              segments,
              segmentsReady,
              canRecompute,
            ),
          ],
          _EntryDropTarget(
            targetDayId: day.id,
            targetIndex: timeline.length,
            empty: timeline.isEmpty,
            onAccept: _acceptDrop,
          ),
        ] else
          for (var index = 0; index < timeline.length; index++)
            _buildEntryRow(
              context,
              ref,
              index,
              segments,
              segmentsReady,
              canRecompute,
            ),
        if (canEdit && !isEditing) ...[
          const SizedBox(height: TpSpacing.s2),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: ValueKey('add-entry-${day.dayNum}'),
              onPressed: () => context.push(
                '/trips/${Uri.encodeComponent(tripId)}/entries/new'
                '?day=${day.dayNum}&mode=search',
              ),
              icon: const Icon(CupertinoIcons.add),
              label: const Text('新增停留點'),
            ),
          ),
        ],
        const SizedBox(height: TpSpacing.s6),
      ],
    );
  }

  Widget _buildEntryRow(
    BuildContext context,
    WidgetRef ref,
    int index,
    List<TripSegment> segments,
    bool segmentsReady,
    bool canRecompute,
  ) {
    final entry = timeline[index];
    final previous = index > 0 ? timeline[index - 1] : null;
    final travel = previous?.travel;
    final travelSegment = previous == null
        ? null
        : _findSegment(segments, previous.id, entry.id);
    final expanded = !isEditing && expandedEntryIds.contains(entry.id);
    // 排序模式不掛選單（`⋯` 也不顯示），長按自然跟著沒有入口。
    final menuController = isEditing ? null : entryMenuControllers[entry.id];
    final canEditInline = canEdit && !isEditing;
    bool showsEditor(InlineEditField field) =>
        !isEditing && inlineEdit.isEditing(entry.id, field);
    final master = entry.master;
    Widget buildTile(BuildContext context) => TimelineEntryTile(
      entry: entry,
      number: index + 1,
      isFirst: index == 0,
      isFocused: entry.id == focusedEntryId,
      compact: isEditing,
      expanded: expanded,
      onTap: isEditing ? null : () => onToggleExpanded(entry.id),
      onLongPress: menuController?.openContext,
      onEditTime: !canEditInline
          ? null
          : () => unawaited(
              inlineEdit.isEditing(entry.id, InlineEditField.time)
                  ? inlineEdit.close()
                  : inlineEdit.open(entry.id, InlineEditField.time),
            ),
      timeEditor: showsEditor(InlineEditField.time)
          ? EntryTimeEditor(
              key: inlineEdit.editorKey,
              tripId: tripId,
              dayNum: day.dayNum,
              entry: entry,
              canEdit: canEdit,
              controller: inlineEdit,
              onSaved: onEntrySaved,
            )
          : null,
      onEditNote: canEditInline && master != null
          ? () => unawaited(inlineEdit.open(entry.id, InlineEditField.note))
          : null,
      noteEditor: master != null && showsEditor(InlineEditField.note)
          ? EntryNoteEditor(
              key: inlineEdit.editorKey,
              tripId: tripId,
              entry: entry,
              poi: master,
              canEdit: canEdit,
              controller: inlineEdit,
              onSaved: onEntrySaved,
            )
          : null,
      mapLinks: isEditing || entry.master == null
          ? null
          : EntryMapLinks(
              poi: entry.master!,
              onError: () => showAppError(context, '無法開啟地圖，請稍後再試'),
            ),
      expandedChild: expanded && (canEdit || entry.alternates.isNotEmpty)
          ? _AlternatesPanel(
              entry: entry,
              canEdit: canEdit,
              settingMaster: settingMasterEntryIds.contains(entry.id),
              onChangePoi: () => unawaited(_changePlace(context, entry)),
              onSetMaster: (alternate) =>
                  onSetMaster(entry, alternate, day.dayNum),
              onMapError: () => showAppError(context, '無法開啟地圖，請稍後再試'),
            )
          : null,
      trailing: isEditing
          ? _EntryDragHandle(
              data: _EntryDragData(
                sourceDayId: day.id,
                sourceIndex: index,
                entry: entry,
              ),
              enabled: !reorderSubmitting,
              positionLabel:
                  '${dayLabel(day.dayNum)}，第 ${index + 1} 項，共 ${timeline.length} 項',
              onMoveUp: index == 0
                  ? null
                  : () => unawaited(
                      onReorder(
                        _EntryDragData(
                          sourceDayId: day.id,
                          sourceIndex: index,
                          entry: entry,
                        ),
                        day.id,
                        index - 1,
                        checkSourceIndex: true,
                      ),
                    ),
              onMoveDown: index == timeline.length - 1
                  ? null
                  : () => unawaited(
                      onReorder(
                        _EntryDragData(
                          sourceDayId: day.id,
                          sourceIndex: index,
                          entry: entry,
                        ),
                        day.id,
                        index + 1,
                        checkSourceIndex: true,
                      ),
                    ),
              onMoveToDay: dayCount > 1
                  ? () => unawaited(onChangeDay(entry, EntryRouteAction.move))
                  : null,
              onDragUpdate: onDragUpdate,
              onDragStopped: onDragStopped,
              feedbackWidth:
                  availableWidth -
                  TpSpacing.s4 * 2 -
                  timelineRailWidth(context) -
                  10,
            )
          : _entryMenu(context, ref, entry, index, menuController),
    );
    final tile = ListenableBuilder(
      listenable: inlineEdit,
      builder: (context, _) => buildTile(context),
    );
    final row = isEditing || !canEdit
        ? tile
        : SwipeToDelete(
            dismissKey: ValueKey('entry-dismiss-${entry.id}'),
            actionLabel: '刪除停留點',
            onDelete: () => _confirmDelete(
              context,
              ref,
              entry,
              source: TpDestructiveConfirmSource.direct,
            ),
            backgroundMargin: const EdgeInsets.only(bottom: TpSpacing.s3),
            child: tile,
          );
    return Container(
      key: entryKeys[entry.id],
      child: Column(
        key: ValueKey('entry-${entry.id}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isEditing &&
              previous != null &&
              (travel != null ||
                  travelSegment != null ||
                  canEdit && segmentsReady))
            _TravelRow(
              travel: travel,
              segment: travelSegment,
              tripId: canEdit ? tripId : null,
              fromEntryId: previous.id,
              toEntryId: entry.id,
              fromName: previous.title,
              toName: entry.title,
              segmentsReady: segmentsReady,
              status: _travelStatusFor(
                segment: travelSegment,
                travel: travel,
                segmentsReady: segmentsReady,
                missingCoords: _missingTravelCoords(previous, entry),
                recomputeStalled:
                    !canRecompute ||
                    ref
                        .watch(entryMutationsProvider(tripId))
                        .stalledDays
                        .contains(day.dayNum),
              ),
            ),
          row,
        ],
      ),
    );
  }

  Widget _entryMenu(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    int index,
    TpMoreMenuController? menuController,
  ) {
    TpActionItem<_EntryMoreAction> item(
      _EntryMoreAction action,
      String name,
      String label, {
      IconData? icon,
      TpActionRole role = TpActionRole.normal,

      /// 暫時不能用的原因：項目變淡，讀屏會念出原因。
      String? unavailable,
    }) => TpActionItem(
      key: ValueKey('entry-$name-${entry.id}'),
      value: action,
      label: label,
      semanticLabel: unavailable == null ? null : '$label，$unavailable，無法使用',
      icon: icon,
      role: role,
      enabled: unavailable == null,
    );

    final master = entry.master;
    final onlyOneDay = dayCount > 1 ? null : '目前行程只有一天';
    final saving = reorderSubmitting ? '正在儲存順序' : null;
    final openMap = item(
      _EntryMoreAction.openMap,
      'open-map',
      '在地圖開啟',
      icon: CupertinoIcons.map,
      unavailable: master?.lat == null || master?.lng == null
          ? '這個停留點沒有位置'
          : null,
    );
    final edit = item(
      _EntryMoreAction.edit,
      'edit',
      '編輯停留點',
      icon: CupertinoIcons.pencil,
    );
    TpActionItem<_EntryMoreAction> move({IconData? icon}) => item(
      _EntryMoreAction.move,
      'move',
      '移到其他天',
      icon: icon,
      unavailable: onlyOneDay,
    );
    final delete = item(
      _EntryMoreAction.delete,
      'delete',
      '刪除停留點',
      icon: CupertinoIcons.delete,
      role: TpActionRole.destructive,
    );
    return TpMoreMenuButton<_EntryMoreAction>(
      key: ValueKey('entry-more-${entry.id}'),
      controller: menuController,
      tooltip: '停留點操作',
      plain: true,
      items: joinActionGroups([
        [openMap],
        if (canEdit) ...[
          [
            edit,
            item(
              _EntryMoreAction.editNote,
              'edit-note',
              '編輯備註',
              icon: CupertinoIcons.doc_text,
              unavailable: master == null ? '這個停留點還沒有正選景點' : null,
            ),
            item(
              _EntryMoreAction.changePoi,
              'change-poi',
              '換景點',
              icon: CupertinoIcons.arrow_right_arrow_left,
            ),
          ],
          [
            item(_EntryMoreAction.reorder, 'reorder', '調整順序'),
            item(
              _EntryMoreAction.moveUp,
              'move-up',
              '上移一格',
              unavailable: index == 0 ? '已經是第一個' : saving,
            ),
            item(
              _EntryMoreAction.moveDown,
              'move-down',
              '下移一格',
              unavailable: index == timeline.length - 1 ? '已經是最後一個' : saving,
            ),
            move(),
            item(
              _EntryMoreAction.copy,
              'copy',
              '複製到其他天',
              unavailable: onlyOneDay,
            ),
          ],
          [delete],
        ],
      ]),
      contextItems: joinActionGroups([
        [openMap],
        if (canEdit) ...[
          [edit, move(icon: CupertinoIcons.folder)],
          [delete],
        ],
      ]),
      onSelected: (action) async {
        if (inlineEdit.isActive &&
            (!await onFinishInlineEdit() || !context.mounted)) {
          return;
        }
        _handleEntryAction(context, ref, entry, index, action);
      },
    );
  }

  Future<void> _changePlace(BuildContext context, TimelineEntry entry) async {
    Widget picker(BuildContext _) => EntryPlacePickerScreen(
      tripId: tripId,
      entryId: entry.id,
      purpose: EntryPlacePurpose.changeMaster,
    );
    final opened = await AppRightPane.open(
      context,
      id: ('entry-place', tripId, entry.id),
      builder: picker,
    );
    if (opened || !context.mounted) return;
    await showAppTaskSheet<void>(context, builder: picker);
  }

  Future<void> _editEntry(BuildContext context, TimelineEntry entry) async {
    final opened = await AppRightPane.open(
      context,
      id: ('entry-edit', tripId, entry.id),
      builder: (_) => EntryEditRouteScreen(
        tripId: tripId,
        entryId: entry.id,
        initialEntry: entry,
      ),
    );
    if (opened || !context.mounted) return;
    await showEntryEditSheet(
      context,
      tripId: tripId,
      args: EntryEditExisting(entry),
    );
  }

  Future<void> _openNoteEditor(BuildContext context, int entryId) async {
    await entryMenuControllers[entryId]?.closed();
    if (context.mounted) {
      await inlineEdit.open(entryId, InlineEditField.note);
    }
  }

  void _handleEntryAction(
    BuildContext context,
    WidgetRef ref,
    TimelineEntry entry,
    int index,
    _EntryMoreAction action,
  ) {
    final dragData = _EntryDragData(
      sourceDayId: day.id,
      sourceIndex: index,
      entry: entry,
    );
    switch (action) {
      case _EntryMoreAction.openMap:
        context.go(
          Uri(
            path: '/map',
            queryParameters: {'tripId': tripId, 'entry': '${entry.id}'},
          ).toString(),
        );
      case _EntryMoreAction.editNote:
        if (!expandedEntryIds.contains(entry.id)) onToggleExpanded(entry.id);
        unawaited(_openNoteEditor(context, entry.id));
      case _EntryMoreAction.moveUp:
      case _EntryMoreAction.moveDown:
        unawaited(
          onReorder(
            dragData,
            day.id,
            action == _EntryMoreAction.moveUp ? index - 1 : index + 1,
            checkSourceIndex: true,
          ),
        );
      case _EntryMoreAction.reorder:
        onStartEditing();
      case _EntryMoreAction.changePoi:
        unawaited(_changePlace(context, entry));
      case _EntryMoreAction.edit:
        unawaited(_editEntry(context, entry));
      case _EntryMoreAction.move:
        unawaited(onChangeDay(entry, EntryRouteAction.move));
      case _EntryMoreAction.copy:
        unawaited(onChangeDay(entry, EntryRouteAction.copy));
      case _EntryMoreAction.delete:
        unawaited(
          _confirmDelete(
            context,
            ref,
            entry,
            source: TpDestructiveConfirmSource.menu,
          ),
        );
    }
  }

  void _requestMissingSegmentRecompute(
    WidgetRef ref,
    List<TimelineEntry> timeline,
    List<TripSegment> segments,
  ) {
    final gapIds = <String>[];
    for (var i = 1; i < timeline.length; i++) {
      final previous = timeline[i - 1];
      final entry = timeline[i];
      if (previous.travel == null) continue;
      if (_missingTravelCoords(previous, entry)) continue;
      final segment = _findSegment(segments, previous.id, entry.id);
      if (segment == null || segment.isStale) {
        gapIds.add('${previous.id}-${entry.id}');
      }
    }
    if (gapIds.isEmpty) return;

    ref
        .read(entryMutationsProvider(tripId).notifier)
        .requestGapRecompute(dayNum: day.dayNum, gapKey: gapIds.join('|'));
  }
}

bool _sameEntryOrder(_EntriesSnapshot a, _EntriesSnapshot b) {
  if (a.length != b.length) return false;
  for (final day in a.entries) {
    final other = b[day.key];
    if (other == null || other.length != day.value.length) return false;
    for (var index = 0; index < day.value.length; index++) {
      if (day.value[index].id != other[index].id) return false;
    }
  }
  return true;
}

class _EntryDragData {
  const _EntryDragData({
    required this.sourceDayId,
    required this.sourceIndex,
    required this.entry,
  });

  final int sourceDayId;
  final int sourceIndex;
  final TimelineEntry entry;
}

class _EntryDragHandle extends StatelessWidget {
  const _EntryDragHandle({
    required this.data,
    required this.enabled,
    required this.positionLabel,
    this.onMoveUp,
    this.onMoveDown,
    this.onMoveToDay,
    required this.onDragUpdate,
    required this.onDragStopped,
    required this.feedbackWidth,
  });

  final _EntryDragData data;
  final bool enabled;
  final String positionLabel;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;
  final VoidCallback? onMoveToDay;
  final ValueChanged<DragUpdateDetails> onDragUpdate;
  final VoidCallback onDragStopped;
  final double feedbackWidth;

  @override
  Widget build(BuildContext context) {
    void invoke(VoidCallback callback) {
      HapticFeedback.selectionClick();
      callback();
    }

    final handle = Semantics(
      key: ValueKey('entry-drag-${data.entry.id}'),
      button: true,
      enabled: enabled,
      liveRegion: !enabled,
      label: '拖曳調整「${data.entry.title}」順序，$positionLabel',
      value: enabled ? null : '正在更新',
      hint: enabled && onMoveToDay != null ? '按下可選擇其他天' : null,
      onTap: enabled && onMoveToDay != null ? () => invoke(onMoveToDay!) : null,
      customSemanticsActions: {
        if (enabled && onMoveUp != null)
          CustomSemanticsAction(label: '上移'): () => invoke(onMoveUp!),
        if (enabled && onMoveDown != null)
          CustomSemanticsAction(label: '下移'): () => invoke(onMoveDown!),
        if (enabled && onMoveToDay != null)
          CustomSemanticsAction(label: '移到其他天'): () => invoke(onMoveToDay!),
      },
      child: const TpInlineEditControlVisual(
        icon: CupertinoIcons.line_horizontal_3,
      ),
    );
    if (!enabled) return Opacity(opacity: 0.45, child: handle);
    final keyboardHandle = CallbackShortcuts(
      bindings: {
        if (onMoveUp != null)
          const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
              invoke(onMoveUp!),
        if (onMoveDown != null)
          const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
              invoke(onMoveDown!),
        if (onMoveToDay != null)
          const SingleActivator(LogicalKeyboardKey.enter): () =>
              invoke(onMoveToDay!),
      },
      child: Focus(child: handle),
    );
    return Draggable<_EntryDragData>(
      data: data,
      maxSimultaneousDrags: 1,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      onDragStarted: HapticFeedback.selectionClick,
      onDragUpdate: onDragUpdate,
      onDragEnd: (_) => onDragStopped(),
      feedback: Material(
        color: Colors.transparent,
        child: SizedBox(
          key: ValueKey('entry-drag-feedback-${data.entry.id}'),
          width: feedbackWidth,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x33000000),
                  blurRadius: 18,
                  offset: Offset(0, 8),
                ),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(TpSpacing.s4),
              child: Text(
                data.entry.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(
                  context,
                ).textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
      ),
      childWhenDragging: Opacity(opacity: 0.30, child: keyboardHandle),
      child: keyboardHandle,
    );
  }
}

class _EntryDropTarget extends StatelessWidget {
  const _EntryDropTarget({
    required this.targetDayId,
    required this.targetIndex,
    required this.onAccept,
    this.empty = false,
  });

  final int targetDayId;
  final int targetIndex;
  final bool empty;
  final Future<void> Function(
    _EntryDragData data,
    int targetDayId,
    int targetIndex,
  )
  onAccept;

  @override
  Widget build(BuildContext context) {
    return DragTarget<_EntryDragData>(
      key: ValueKey('entry-drop-$targetDayId-$targetIndex'),
      onWillAcceptWithDetails: (_) {
        HapticFeedback.selectionClick();
        return true;
      },
      onAcceptWithDetails: (details) {
        HapticFeedback.lightImpact();
        unawaited(onAccept(details.data, targetDayId, targetIndex));
      },
      builder: (context, candidates, rejected) => SizedBox(
        height: empty ? TpSpacing.tapMin : 12,
        child: AnimatedContainer(
          duration: TpMotion.resolve(context, TpMotion.fast),
          margin: EdgeInsets.symmetric(horizontal: timelineRailWidth(context)),
          decoration: BoxDecoration(
            color: candidates.isEmpty
                ? Colors.transparent
                : Theme.of(
                    context,
                  ).colorScheme.tintFill.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(8),
            border: candidates.isEmpty
                ? null
                : Border.all(color: Theme.of(context).colorScheme.tintFill),
          ),
          alignment: Alignment.center,
          child: candidates.isNotEmpty
              ? Text(
                  '放到這裡',
                  key: ValueKey('entry-drop-label-$targetDayId-$targetIndex'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                )
              : empty
              ? Text(
                  '拖曳停留點到 DAY',
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _AlternatesPanel extends StatelessWidget {
  const _AlternatesPanel({
    required this.entry,
    required this.canEdit,
    required this.settingMaster,
    required this.onChangePoi,
    required this.onSetMaster,
    required this.onMapError,
  });

  final TimelineEntry entry;
  final bool canEdit;
  final bool settingMaster;
  final VoidCallback onChangePoi;
  final Future<void> Function(EntryPoiInfo alternate) onSetMaster;
  final VoidCallback onMapError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: ValueKey('entry-alternates-${entry.id}'),
      width: double.infinity,
      padding: const EdgeInsets.all(TpSpacing.s3),
      decoration: BoxDecoration(
        color: theme.colorScheme.tone(TpTone.cocoa).container,
        borderRadius: BorderRadius.circular(TpRadius.cell),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('備選景點', style: theme.textTheme.titleSmall),
          const SizedBox(height: TpSpacing.s2),
          if (entry.alternates.isEmpty) ...[
            Text(
              '尚無備選景點',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            TextButton.icon(
              key: ValueKey('entry-change-poi-empty-${entry.id}'),
              onPressed: onChangePoi,
              icon: const Icon(CupertinoIcons.arrow_2_circlepath),
              label: const Text('換景點'),
            ),
          ] else
            for (final alternate in entry.alternates)
              Padding(
                padding: const EdgeInsets.only(bottom: TpSpacing.s2),
                child: _AlternateCard(
                  alternate: alternate,
                  settingMaster: settingMaster,
                  onSetMaster: canEdit ? () => onSetMaster(alternate) : null,
                  onMapError: onMapError,
                ),
              ),
        ],
      ),
    );
  }
}

class _AlternateCard extends StatelessWidget {
  const _AlternateCard({
    required this.alternate,
    required this.settingMaster,
    required this.onSetMaster,
    required this.onMapError,
  });

  final EntryPoiInfo alternate;
  final bool settingMaster;
  final Future<void> Function()? onSetMaster;
  final VoidCallback onMapError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category =
        poiCategoryLabel(alternate.category) ?? kPoiTypeLabels[alternate.type];
    final facts = <String>[
      if (alternate.rating != null) '★ ${alternate.rating!.toStringAsFixed(1)}',
      if (alternate.price?.trim().isNotEmpty ?? false) alternate.price!.trim(),
      if (alternate.hours?.trim().isNotEmpty ?? false) alternate.hours!.trim(),
      if (alternate.reservation?.trim().isNotEmpty ?? false)
        alternate.reservation!.trim(),
    ];
    return Container(
      key: ValueKey('alternate-${alternate.poiId}'),
      padding: const EdgeInsets.all(TpSpacing.s3),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: TpSpacing.s2,
            runSpacing: TpSpacing.s1,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                alternate.name?.trim().isNotEmpty ?? false
                    ? alternate.name!.trim()
                    : '未命名停留點',
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (category != null)
                Text(
                  category,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: TpSpacing.s1),
          EntryMapLinks(poi: alternate, onError: onMapError),
          if (facts.isNotEmpty) ...[
            const SizedBox(height: TpSpacing.s1),
            Text(
              facts.join(' · '),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (alternate.description?.trim().isNotEmpty ?? false) ...[
            const SizedBox(height: TpSpacing.s1),
            NoteLinkText(alternate.description!.trim()),
          ],
          if (alternate.note?.trim().isNotEmpty ?? false) ...[
            const SizedBox(height: TpSpacing.s1),
            NoteLinkText('備註：${alternate.note!.trim()}'),
          ],
          if (onSetMaster case final setMaster?) ...[
            const SizedBox(height: TpSpacing.s2),
            TpButton(
              key: ValueKey('alternate-set-master-${alternate.poiId}'),
              label: '設為正選',
              onPressed: settingMaster ? null : () => unawaited(setMaster()),
              icon: CupertinoIcons.arrow_turn_down_left,
              size: TpButtonSize.inline,
              role: TpButtonRole.secondary,
              busy: settingMaster,
            ),
          ],
        ],
      ),
    );
  }
}

/// 依相鄰兩端 entry id 比對 travel pill 對應的 segment。
TripSegment? _findSegment(List<TripSegment> segments, int fromId, int toId) {
  for (final s in segments) {
    if (s.fromEntryId == fromId && s.toEntryId == toId) return s;
  }
  return null;
}

bool _missingTravelCoords(TimelineEntry from, TimelineEntry to) {
  bool missing(TimelineEntry entry) {
    final master = entry.master;
    return master?.lat == null || master?.lng == null;
  }

  return missing(from) || missing(to);
}

/// 移動段這一列的狀態;由呼叫端一次算好,列本身只負責顯示。
enum _TravelStatus {
  /// 沒有要提示的狀況。
  ok,

  /// 兩端缺座標,後端算不了車程。
  missingCoords,

  /// 交通重算已經卡住(排過重算但一直沒回來)。
  recomputeStalled,

  /// 交通重算進行中(segment 缺或 stale)。
  recomputing;

  String? get label => switch (this) {
    ok => null,
    missingCoords => '缺座標，無法計算車程',
    recomputeStalled => '車程待更新',
    recomputing => '車程重新計算中',
  };
}

_TravelStatus _travelStatusFor({
  required TripSegment? segment,
  required Travel? travel,
  required bool segmentsReady,
  required bool missingCoords,
  required bool recomputeStalled,
}) {
  final missingSegment = segmentsReady && segment == null && travel != null;
  if (!missingSegment && segment?.isStale != true) return _TravelStatus.ok;
  if (missingCoords) return _TravelStatus.missingCoords;
  if (recomputeStalled) return _TravelStatus.recomputeStalled;
  return _TravelStatus.recomputing;
}

/// travel pill 列：沿用 D1 的固定 rail + 內容起點，可編輯或補建交通 segment。
class _TravelRow extends StatelessWidget {
  const _TravelRow({
    required this.travel,
    required this.fromEntryId,
    required this.toEntryId,
    required this.fromName,
    required this.toName,
    required this.segmentsReady,
    this.segment,
    this.tripId,
    this.status = _TravelStatus.ok,
  });

  final Travel? travel;
  final int fromEntryId;
  final int toEntryId;
  final String fromName;
  final String toName;
  final bool segmentsReady;
  final TripSegment? segment;
  final String? tripId;
  final _TravelStatus status;

  @override
  Widget build(BuildContext context) {
    final railLineColor = Theme.of(context).colorScheme.outlineVariant;
    final seg = segment;
    Widget pill = TravelPill(
      travel: travel,
      segment: seg,
      missing: seg == null && travel == null,
      statusLabel: status.label,
    );
    final id = tripId;
    final canEdit = seg != null || segmentsReady;
    if (id != null && canEdit) {
      pill = InkWell(
        key: seg != null
            ? ValueKey('travel-edit-${seg.id}')
            : ValueKey('travel-create-$fromEntryId-$toEntryId'),
        onTap: () => showTravelEditSheet(
          context,
          tripId: id,
          segment: seg,
          fromEntryId: fromEntryId,
          toEntryId: toEntryId,
          travel: travel,
          fromName: fromName,
          toName: toName,
          statusLabel: status.label,
        ),
        borderRadius: BorderRadius.circular(TpRadius.md),
        // pill 視覺約 34pt；可點區補到 HIG 最小 44pt，視覺不變。
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TpSpacing.tapMin),
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: 1,
            heightFactor: 1,
            child: pill,
          ),
        ),
      );
      pill = Semantics(hint: '編輯交通方式', child: pill);
    }

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 64),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(
              width: timelineRailWidth(context),
              child: Center(child: Container(width: 1, color: railLineColor)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: pill),
            ),
          ],
        ),
      ),
    );
  }
}

/// loading skeleton：非動畫灰階條列。
class _TimelineSkeleton extends StatelessWidget {
  const _TimelineSkeleton();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      key: const ValueKey('timeline-loading-state'),
      liveRegion: true,
      label: '正在載入行程時間軸',
      child: ListView(
        key: const ValueKey('timeline-skeleton'),
        padding: const EdgeInsets.all(TpSpacing.s4),
        children: const [
          _SkeletonBlock(width: 120, height: 14),
          SizedBox(height: TpSpacing.s3),
          _SkeletonBlock(height: 72),
          SizedBox(height: TpSpacing.s3),
          _SkeletonBlock(height: 72),
          SizedBox(height: TpSpacing.s3),
          _SkeletonBlock(height: 72),
          SizedBox(height: TpSpacing.s6),
          _SkeletonBlock(width: 120, height: 14),
          SizedBox(height: TpSpacing.s3),
          _SkeletonBlock(height: 72),
          SizedBox(height: TpSpacing.s3),
          _SkeletonBlock(height: 72),
        ],
      ),
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  const _SkeletonBlock({this.width, required this.height});

  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
    );
  }
}

/// 載入失敗：訊息 + 重試。
class _TimelineError extends StatelessWidget {
  const _TimelineError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Semantics(
      key: const ValueKey('timeline-error-state'),
      liveRegion: true,
      label: '行程時間軸載入失敗',
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_circle,
              size: 32,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: TpSpacing.s2),
            Text(
              '行程載入失敗，請檢查網路後再試',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: TpSpacing.s4),
            FilledButton(onPressed: onRetry, child: const Text('重試')),
          ],
        ),
      ),
    );
  }
}

/// 尚無日程資料的空狀態。
class _EmptyTimeline extends StatelessWidget {
  const _EmptyTimeline();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Center(
      child: Text(
        '這趟行程還沒有任何安排',
        style: theme.textTheme.bodyLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

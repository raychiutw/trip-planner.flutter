import 'dart:async';
import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/trip_pane_link.dart';
import '../../app/right_pane.dart';
import '../../api/api_error.dart';
import '../../app/error_message.dart';
import '../../api/providers.dart';
import '../../app/adaptive.dart';
import '../../app/app_feedback.dart';
import '../../app/clock.dart';
import '../../app/my_trips.dart';
import '../../app/right_pane.dart';
import '../../models/display_format.dart';
import '../../models/trip.dart';
import '../../models/trip_countdown.dart';
import '../../models/trip_countries.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_action_item.dart';
import '../../ui/tp_app_bar.dart';
import '../../ui/tp_brand_hero.dart';
import '../../ui/tp_more_menu.dart';
import '../../ui/tp_root_scaffold.dart';
import '../../ui/tp_segmented_control.dart';
import '../../ui/swipe_to_delete.dart';
import 'current_trip_provider.dart';
import 'next_trip.dart';
import 'trip_archive.dart';
import 'trip_card.dart';
import 'trip_search.dart';

const int _maxTripImportChars = 512 * 1024;

/// 匯入 JSON 檔案選擇器；widget test 以 provider override 注入假檔案。
final tripImportFilePickerProvider = Provider<TripImportFilePicker>(
  (ref) => const FileSelectorTripImportFilePicker(),
);

/// 匯出 JSON 檔案寫入器；widget test 以 provider override 避免原生 save dialog。
final tripExportFileWriterProvider = Provider<TripExportFileWriter>(
  (ref) => const FileSelectorTripExportFileWriter(),
);

class TripImportFile {
  const TripImportFile({
    required this.name,
    required this.length,
    required this.content,
  });

  final String name;
  final int length;
  final String content;
}

abstract class TripImportFilePicker {
  const TripImportFilePicker();

  Future<TripImportFile?> pick();
}

class FileSelectorTripImportFilePicker implements TripImportFilePicker {
  const FileSelectorTripImportFilePicker();

  @override
  Future<TripImportFile?> pick() async {
    final file = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'JSON',
          extensions: ['json'],
          mimeTypes: ['application/json'],
        ),
      ],
    );
    if (file == null) return null;
    return TripImportFile(
      name: file.name,
      length: await file.length(),
      content: await file.readAsString(),
    );
  }
}

abstract class TripExportFileWriter {
  const TripExportFileWriter();

  Future<bool> save({required String suggestedName, required String content});
}

class FileSelectorTripExportFileWriter implements TripExportFileWriter {
  const FileSelectorTripExportFileWriter();

  @override
  Future<bool> save({
    required String suggestedName,
    required String content,
  }) async {
    final location = await getSaveLocation(
      suggestedName: suggestedName,
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'JSON',
          extensions: ['json'],
          mimeTypes: ['application/json'],
        ),
      ],
    );
    if (location == null) return false;
    final file = XFile.fromData(
      Uint8List.fromList(utf8.encode(content)),
      mimeType: 'application/json',
      name: suggestedName,
    );
    await file.saveTo(location.path);
    return true;
  }
}

/// 行程清單排序方式。
enum TripSortOrder {
  /// 預設：保留伺服器回傳順序。
  defaultOrder,

  /// 名稱 A→Z：依 displayTitle 升冪排列。
  nameAsc,

  /// 最新編輯：updatedAt 由新到舊（缺漏排最後）。
  updatedDesc,

  /// 出發日：startDate 由近到遠（缺漏排最後）。
  startDateAsc,
}

/// 行程清單篩選分頁。
enum TripFilter {
  /// 全部行程。
  all,

  /// 我的：ownerUserId == 當前 user。
  mine,

  /// 共編：ownerUserId != 當前 user。
  shared,

  /// 已歸檔：archivedAt 不為 null（不分角色）。其他三個篩選只算未歸檔。
  archived,
}

enum _TripsToolbarAction {
  importJson,
  defaultOrder,
  nameAsc,
  updatedDesc,
  startDateAsc,
}

/// 行程清單（root tab「行程」分頁）：搜尋框 + 分段篩選
/// + 下拉更新 + 單欄卡片清單。搜尋/篩選在內容最上方,隨內容捲動(Notes/Mail 慣例)。
/// 點卡片進詳情；「⋯」與長按開同一份錨定選單（分享/共編/健檢、匯出、刪除須二次確認）。
class TripsListScreen extends ConsumerStatefulWidget {
  const TripsListScreen({super.key});

  @override
  ConsumerState<TripsListScreen> createState() => _TripsListScreenState();
}

class _TripsListScreenState extends ConsumerState<TripsListScreen> {
  TripSortOrder _sortOrder = TripSortOrder.defaultOrder;
  TripFilter _filterTab = TripFilter.all;
  bool _isImporting = false;
  String? _exportingTripId;
  final Set<String> _deletingTripIds = {};
  final Set<String> _hiddenTripIds = {};

  /// 每張卡一份，讓「⋯」與長按開同一份選單。
  final Map<String, TpMoreMenuController> _tripMenuControllers = {};

  /// 篩選分頁:全部 / 我的(ownerUserId == 當前 user)/ 共編(ownerUserId != 當前 user)
  /// 皆只算未歸檔;已歸檔列出 archivedAt 非 null 的行程。
  /// currentUserId 為 null(未登入/載入中)時「我的/共編」皆回空,避免誤判。
  List<TripSummary> _filterByTab(
    List<TripSummary> trips,
    String? currentUserId,
  ) {
    if (_filterTab == TripFilter.archived) {
      return trips.where((t) => t.isArchived).toList();
    }
    final active = trips.where((t) => !t.isArchived);
    switch (_filterTab) {
      case TripFilter.all:
        return active.toList();
      case TripFilter.mine:
        return active
            .where(
              (t) => t.ownerUserId != null && t.ownerUserId == currentUserId,
            )
            .toList();
      case TripFilter.shared:
        return active
            .where(
              (t) => t.ownerUserId != null && t.ownerUserId != currentUserId,
            )
            .toList();
      case TripFilter.archived:
        throw StateError('Handled above');
    }
  }

  /// 在 filter + search 之後套用排序。
  List<TripSummary> _sort(List<TripSummary> trips) {
    if (_sortOrder == TripSortOrder.defaultOrder) return trips;
    final sorted = List<TripSummary>.from(trips);
    switch (_sortOrder) {
      case TripSortOrder.defaultOrder:
        break;
      case TripSortOrder.nameAsc:
        sorted.sort((a, b) => a.displayTitle.compareTo(b.displayTitle));
      case TripSortOrder.updatedDesc:
        // updatedAt 由新到舊;缺漏(null/空)排最後。
        sorted.sort((a, b) => _compareNullableDesc(a.updatedAt, b.updatedAt));
      case TripSortOrder.startDateAsc:
        // startDate 由近到遠;缺漏(null/空)排最後。
        sorted.sort((a, b) => _compareNullableAsc(a.startDate, b.startDate));
    }
    return sorted;
  }

  /// 字串升冪比較,null/空值一律排到最後。
  int _compareNullableAsc(String? a, String? b) {
    final aEmpty = a == null || a.isEmpty;
    final bEmpty = b == null || b.isEmpty;
    if (aEmpty && bEmpty) return 0;
    if (aEmpty) return 1;
    if (bEmpty) return -1;
    return a.compareTo(b);
  }

  /// 字串降冪比較,null/空值一律排到最後。
  int _compareNullableDesc(String? a, String? b) {
    final aEmpty = a == null || a.isEmpty;
    final bEmpty = b == null || b.isEmpty;
    if (aEmpty && bEmpty) return 0;
    if (aEmpty) return 1;
    if (bEmpty) return -1;
    return b.compareTo(a);
  }

  @override
  Widget build(BuildContext context) {
    final myTripsAsync = ref.watch(myTripsProvider);
    final currentUserId = ref.watch(authStateProvider).value?.id;
    final theme = Theme.of(context);
    final searchController = ref.watch(tripSearchControllerProvider);
    final query = ref.watch(tripSearchQueryProvider);
    final searchInSidebar =
        (AppRightPaneScope.maybeOf(context)?.layout ?? AppPaneLayout.compact) !=
        AppPaneLayout.compact;

    return TpRootScaffold(
      header: TpRootHeaderConfig(
        pageName: '我的行程',
        actions: [
          TpToolbarActionGroup(
            children: [
              TpToolbarIconButton(
                key: const ValueKey('trips-create-button'),
                icon: CupertinoIcons.add,
                tooltip: '新增行程',
                onPressed: () => context.push('/new-trip'),
              ),
              TpMoreMenuButton<_TripsToolbarAction>(
                key: const ValueKey('trips-sort-button'),
                tooltip: '更多',
                busy: _isImporting,
                onSelected: _handleToolbarAction,
                items: [
                  const TpActionItem(
                    key: ValueKey('trips-list-import-trigger'),
                    value: _TripsToolbarAction.importJson,
                    icon: CupertinoIcons.cloud_upload,
                    label: '匯入行程 JSON',
                  ),
                  _buildSortMenuAction(
                    action: _TripsToolbarAction.defaultOrder,
                    order: TripSortOrder.defaultOrder,
                    label: '預設順序',
                    dividerBefore: true,
                  ),
                  _buildSortMenuAction(
                    action: _TripsToolbarAction.nameAsc,
                    order: TripSortOrder.nameAsc,
                    label: '名稱 A→Z',
                  ),
                  _buildSortMenuAction(
                    action: _TripsToolbarAction.updatedDesc,
                    order: TripSortOrder.updatedDesc,
                    label: '最新編輯',
                  ),
                  _buildSortMenuAction(
                    action: _TripsToolbarAction.startDateAsc,
                    order: TripSortOrder.startDateAsc,
                    label: '出發日',
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      body: TpRootScrollView(
        onRefresh: () => ref.refresh(myTripsProvider.future),
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              children: [
                if (!searchInSidebar)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      TpSpacing.s4,
                      TpSpacing.s2,
                      TpSpacing.s4,
                      TpSpacing.s2,
                    ),
                    child: AppSearchField(
                      fieldKey: const ValueKey('trips-search-field'),
                      controller: searchController,
                      placeholder: '搜尋行程',
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    TpSpacing.s4,
                    0,
                    TpSpacing.s4,
                    TpSpacing.s2,
                  ),
                  child: TpSegmentedControl<TripFilter>(
                    value: _filterTab,
                    options: const {
                      TripFilter.all: '全部',
                      TripFilter.mine: '我的',
                      TripFilter.shared: '共編',
                      TripFilter.archived: '已歸檔',
                    },
                    onChanged: (value) {
                      setState(() {
                        _filterTab = value;
                      });
                    },
                  ),
                ),
                if (searchInSidebar && query.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: TpSpacing.s4,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: TextButton.icon(
                        key: const ValueKey('trips-search-condition'),
                        onPressed: searchController.clear,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(
                          CupertinoIcons.xmark,
                          size: 16,
                          semanticLabel: '清除搜尋',
                        ),
                        label: Text(
                          '搜尋「$query」',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          ..._buildBodySlivers(context, myTripsAsync, currentUserId, theme),
        ],
      ),
    );
  }

  TpActionItem<_TripsToolbarAction> _buildSortMenuAction({
    required _TripsToolbarAction action,
    required TripSortOrder order,
    required String label,
    bool dividerBefore = false,
  }) {
    // 排序是值選項：只以勾選標示目前排序，不配圖示。
    return TpActionItem(
      value: action,
      selected: _sortOrder == order,
      label: label,
      dividerBefore: dividerBefore,
    );
  }

  void _handleToolbarAction(_TripsToolbarAction action) {
    if (action == _TripsToolbarAction.importJson) {
      _importTripFromJson();
      return;
    }
    final order = switch (action) {
      _TripsToolbarAction.defaultOrder => TripSortOrder.defaultOrder,
      _TripsToolbarAction.nameAsc => TripSortOrder.nameAsc,
      _TripsToolbarAction.updatedDesc => TripSortOrder.updatedDesc,
      _TripsToolbarAction.startDateAsc => TripSortOrder.startDateAsc,
      _TripsToolbarAction.importJson => throw StateError('Handled above'),
    };
    setState(() => _sortOrder = order);
  }

  /// 依 async 狀態回傳 body sliver 清單(接在搜尋/篩選 sliver 之後)。
  List<Widget> _buildBodySlivers(
    BuildContext context,
    AsyncValue<List<TripSummary>> myTripsAsync,
    String? currentUserId,
    ThemeData theme,
  ) {
    return myTripsAsync.when(
      data: (trips) {
        final visibleTrips = trips
            .where((trip) => !_hiddenTripIds.contains(trip.tripId))
            .toList();
        // 串接:filter(分頁) → search(關鍵字) → sort(排序)。
        final filtered = _sort(
          searchTrips(
            _filterByTab(visibleTrips, currentUserId),
            ref.watch(tripSearchQueryProvider),
          ),
        );
        if (visibleTrips.isEmpty) {
          return const [
            SliverFillRemaining(hasScrollBody: false, child: _EmptyHero()),
          ];
        }
        if (filtered.isEmpty) {
          return [
            SliverFillRemaining(
              hasScrollBody: false,
              child:
                  _filterTab == TripFilter.archived &&
                      ref.watch(tripSearchQueryProvider).isEmpty
                  ? _buildNoArchived(theme)
                  : _buildNoResults(theme),
            ),
          ];
        }
        final now = ref.watch(clockProvider)();
        final next = pickNextTrip(filtered, now);
        final others = next == null
            ? filtered
            : filtered.where((t) => t != next.trip).toList();
        return [
          if (next != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                TpSpacing.s2,
                TpSpacing.s4,
                0,
              ),
              sliver: SliverToBoxAdapter(
                child: _buildNextTripHero(
                  context,
                  next.trip,
                  next.countdown,
                  currentUserId,
                ),
              ),
            ),
          if (next != null && others.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  TpSpacing.s5,
                  22,
                  TpSpacing.s5,
                  6,
                ),
                child: Semantics(
                  header: true,
                  child: Text(
                    '其他行程',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          if (others.isNotEmpty)
            _buildTripListSliver(
              context,
              others,
              currentUserId,
              now: now,
              topPadding: next == null ? TpSpacing.s4 : 0,
            ),
          if (others.isEmpty)
            const SliverToBoxAdapter(child: SizedBox(height: TpSpacing.s4)),
        ];
      },
      error: (error, stackTrace) => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _ErrorState(onRetry: () => ref.invalidate(myTripsProvider)),
        ),
      ],
      loading: () => [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Semantics(
            key: const ValueKey('trips-loading-state'),
            liveRegion: true,
            label: '正在載入行程清單',
            child: const Center(child: CircularProgressIndicator.adaptive()),
          ),
        ),
      ],
    );
  }

  Future<void> _importTripFromJson() async {
    setState(() => _isImporting = true);
    try {
      final file = await ref.read(tripImportFilePickerProvider).pick();
      if (!mounted || file == null) return;
      // 後端以 text.length（UTF-16 字元數）判斷，這裡同單位；file.length 是位元組，中文檔會被誤擋（#1601）
      if (file.content.length > _maxTripImportChars) {
        _showImportError('檔案過大（上限 512KB）');
        return;
      }

      final decodedJson = jsonDecode(file.content);
      if (decodedJson is! Map || decodedJson['schemaVersion'] != 1) {
        _showImportError('不支援的匯出格式（需 schemaVersion 1）');
        return;
      }

      final tripId = await ref
          .read(tripRepositoryProvider)
          .importTripJson(file.content);
      if (!mounted) return;
      ref.invalidate(myTripsProvider);
      _showActionMessage('匯入成功');
      unawaited(ref.read(currentTripIdProvider.notifier).select(tripId));
      context.go('/trips/$tripId');
    } on FormatException {
      if (!mounted) return;
      _showImportError('不是有效的 JSON 檔');
    } on ApiError catch (error) {
      if (!mounted) return;
      _showImportError(
        tripLimitMessage(error) ??
            userFacingApiError(error, fallback: '匯入失敗，請稍後再試'),
      );
    } on Exception {
      if (!mounted) return;
      _showImportError('匯入失敗，請稍後再試');
    } finally {
      if (mounted) {
        setState(() => _isImporting = false);
      }
    }
  }

  Future<void> _exportTripToJson(TripSummary trip) async {
    if (_exportingTripId != null) return;
    setState(() => _exportingTripId = trip.tripId);
    try {
      final export = await ref
          .read(tripRepositoryProvider)
          .exportTripJson(trip.tripId);
      final saved = await ref
          .read(tripExportFileWriterProvider)
          .save(suggestedName: export.fileName, content: export.content);
      if (!mounted) return;
      _showActionMessage(saved ? '匯出成功' : '已取消匯出');
    } on Exception {
      if (!mounted) return;
      showAppError(
        context,
        '匯出失敗，請稍後再試',
        onRetry: () => unawaited(_exportTripToJson(trip)),
      );
    } finally {
      if (mounted) {
        setState(() => _exportingTripId = null);
      }
    }
  }

  void _showActionMessage(String message) {
    showAppNotice(context, message);
  }

  void _showImportError(String message) {
    showAppError(
      context,
      message,
      onRetry: () => unawaited(_importTripFromJson()),
    );
  }

  Widget _buildNoArchived(ThemeData theme) {
    return Center(
      child: Semantics(
        key: const ValueKey('trips-no-archived'),
        container: true,
        liveRegion: true,
        child: Text(
          '目前沒有已歸檔行程。歸檔行程會在這裡顯示。',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Widget _buildNoResults(ThemeData theme) {
    return Center(
      child: Semantics(
        key: const ValueKey('trips-no-results'),
        container: true,
        liveRegion: true,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '找不到符合的行程',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (ref.watch(tripSearchQueryProvider).isNotEmpty)
              TextButton(
                onPressed: ref.watch(tripSearchControllerProvider).clear,
                child: const Text('清除搜尋'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildNextTripHero(
    BuildContext context,
    TripSummary trip,
    TripCountdown countdown,
    String? currentUserId,
  ) {
    final isDeleting = _deletingTripIds.contains(trip.tripId);
    final menuController = _tripMenuControllers.putIfAbsent(
      trip.tripId,
      TpMoreMenuController.new,
    );
    final countdownStat = tripCountdownStat(countdown);
    final subtitle = formatTripDatesWithCompanions(
      trip.startDate,
      trip.endDate,
      trip.memberCount,
    );
    final countdownText = '${countdownStat.label} ${countdownStat.value}';
    return IgnorePointer(
      key: const ValueKey('trips-next-hero'),
      ignoring: isDeleting,
      child: Stack(
        children: [
          Semantics(
            key: const ValueKey('trips-next-hero-open'),
            container: true,
            button: true,
            label: [
              '下一趟：${trip.displayTitle}',
              ?subtitle,
              countdownText,
            ].join('，'),
            excludeSemantics: true,
            onTap: isDeleting ? null : () => _openTrip(context, trip),
            onLongPress: isDeleting ? null : menuController.open,
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(TpRadius.hero),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _openTrip(context, trip),
                onLongPress: menuController.open,
                child: TpBrandHero(
                  eyebrowIcon: CupertinoIcons.location_solid,
                  eyebrow: [
                    '下一趟',
                    ...parseTripCountries(trip.countries).map(countryName),
                  ].join(' · '),
                  title: trip.displayTitle,
                  subtitle: subtitle,
                  stackStatsAtLargeText: true,
                  stats: [
                    if (trip.totalDays case final days?)
                      TpBrandHeroStat(label: '天數', value: '$days 天'),
                    if (trip.memberCount case final members? when members > 0)
                      TpBrandHeroStat(label: '旅伴', value: '$members 人'),
                    TpBrandHeroStat(
                      label: countdownStat.label,
                      value: countdownStat.value,
                      emphasized: true,
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            top: TpSpacing.s2,
            right: TpSpacing.s2,
            child: _tripMenu(
              context,
              trip,
              menuController,
              isOwner:
                  currentUserId != null && trip.ownerUserId == currentUserId,
            ),
          ),
          if (isDeleting)
            Positioned.fill(
              child: _deletingOverlay(context, trip, TpRadius.hero),
            ),
        ],
      ),
    );
  }

  void _openTrip(BuildContext context, TripSummary trip) {
    unawaited(ref.read(currentTripIdProvider.notifier).select(trip.tripId));
    context.go('/trips/${trip.tripId}');
  }

  Widget _deletingOverlay(
    BuildContext context,
    TripSummary trip,
    double radius,
  ) {
    return Semantics(
      key: ValueKey('trip-delete-progress-${trip.tripId}'),
      liveRegion: true,
      label: '正在刪除「${trip.displayTitle}」',
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.72),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: const Center(child: CircularProgressIndicator.adaptive()),
      ),
    );
  }

  Widget _buildTripListSliver(
    BuildContext context,
    List<TripSummary> trips,
    String? currentUserId, {
    required DateTime now,
    required double topPadding,
  }) {
    // 底部淨空由 TpRootScrollView 統一提供，這裡不再自行處理。
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        TpSpacing.s4,
        topPadding,
        TpSpacing.s4,
        TpSpacing.s4,
      ),
      sliver: SliverList.separated(
        itemCount: trips.length,
        separatorBuilder: (context, index) =>
            const SizedBox(height: TpSpacing.s3),
        itemBuilder: (context, index) {
          final trip = trips[index];
          final isDeleting = _deletingTripIds.contains(trip.tripId);
          final menuController = _tripMenuControllers.putIfAbsent(
            trip.tripId,
            TpMoreMenuController.new,
          );
          return IgnorePointer(
            ignoring: isDeleting,
            child: SwipeToDelete(
              dismissKey: ValueKey('trip-dismiss-${trip.tripId}'),
              onDelete: () => _confirmAndDeleteTrip(
                context,
                trip,
                source: TpDestructiveConfirmSource.direct,
              ),
              child: Stack(
                children: [
                  TripCard(
                    trip: trip,
                    currentUserId: currentUserId,
                    ended:
                        tripSummaryCountdown(trip, now) is TripCountdownEnded,
                    onTap: isDeleting ? null : () => _openTrip(context, trip),
                    onLongPress: isDeleting ? null : menuController.open,
                    moreMenu: isDeleting
                        ? null
                        : _tripMenu(
                            context,
                            trip,
                            menuController,
                            isOwner:
                                currentUserId != null &&
                                trip.ownerUserId == currentUserId,
                          ),
                  ),
                  if (isDeleting)
                    Positioned.fill(
                      child: _deletingOverlay(context, trip, TpRadius.grouped),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// 卡片「⋯」與長按共用的錨定選單：上排分享／共編／行程健檢，下方匯出與分組刪除。
  Widget _tripMenu(
    BuildContext context,
    TripSummary trip,
    TpMoreMenuController menuController, {
    required bool isOwner,
  }) {
    return TpMoreMenuButton<_TripListAction>(
      key: ValueKey('trip-card-more-${trip.tripId}'),
      controller: menuController,
      tooltip: '行程選項',
      plain: true,
      quickActions: [
        TpActionItem(
          key: ValueKey('trip-menu-share-${trip.tripId}'),
          label: '分享',
          value: _TripListAction.share,
          icon: CupertinoIcons.share,
        ),
        TpActionItem(
          key: ValueKey('trip-menu-collab-${trip.tripId}'),
          label: '共編',
          semanticLabel: '共編設定',
          value: _TripListAction.collab,
          icon: CupertinoIcons.person_2,
        ),
        TpActionItem(
          key: ValueKey('trip-menu-health-${trip.tripId}'),
          label: '行程健檢',
          value: _TripListAction.health,
          icon: CupertinoIcons.sparkles,
        ),
      ],
      items: [
        if (_exportingTripId == null)
          TpActionItem(
            key: ValueKey('trip-menu-export-${trip.tripId}'),
            label: '匯出 JSON',
            value: _TripListAction.exportJson,
            icon: CupertinoIcons.square_arrow_down,
          ),
        // 歸檔只有擁有者能做；旅伴的選單不出現（不放無權限的動作）。
        if (isOwner)
          TpActionItem(
            key: ValueKey('trip-menu-archive-${trip.tripId}'),
            label: trip.isArchived ? '取消歸檔' : '歸檔行程',
            value: _TripListAction.archive,
            icon: trip.isArchived
                ? CupertinoIcons.arrow_up_bin
                : CupertinoIcons.archivebox,
          ),
        TpActionItem(
          key: ValueKey('trip-menu-delete-${trip.tripId}'),
          label: '刪除行程',
          value: _TripListAction.delete,
          dividerBefore: true,
          role: TpActionRole.destructive,
          icon: CupertinoIcons.delete,
        ),
      ],
      onSelected: (action) =>
          unawaited(_handleTripAction(context, trip, action)),
    );
  }

  Future<void> _handleTripAction(
    BuildContext context,
    TripSummary trip,
    _TripListAction action,
  ) async {
    switch (action) {
      case _TripListAction.share:
        if (AppRightPane.isAvailable(context)) {
          context.go(tripPaneLocation(trip.tripId, TripPaneTask.share));
        } else {
          context.push('/share-trip/${trip.tripId}');
        }
      case _TripListAction.collab:
        context.push('/collab/${trip.tripId}');
      case _TripListAction.health:
        context.push('/trips/${Uri.encodeComponent(trip.tripId)}/health');
      case _TripListAction.exportJson:
        await _exportTripToJson(trip);
      case _TripListAction.archive:
        await confirmAndSetTripArchived(
          context,
          ref,
          tripId: trip.tripId,
          title: trip.displayTitle,
          archived: trip.isArchived,
          onChanged: () => ref.invalidate(myTripsProvider),
        );
      case _TripListAction.delete:
        await _confirmAndDeleteTrip(
          context,
          trip,
          source: TpDestructiveConfirmSource.menu,
        );
    }
  }

  /// 依觸發來源確認刪除 → deleteTrip → invalidate refresh。
  Future<void> _confirmAndDeleteTrip(
    BuildContext context,
    TripSummary trip, {
    required TpDestructiveConfirmSource source,
  }) async {
    if (_deletingTripIds.contains(trip.tripId)) return;
    final confirmedDelete = await showAppDestructiveConfirm(
      context,
      source: source,
      title: '刪除行程',
      message:
          '確定要刪除「${trip.displayTitle}」嗎？'
          '這會刪除其中所有行程日與停留點。此動作無法復原。',
      confirmLabel: '刪除',
    );
    if (!confirmedDelete || !context.mounted) return;
    await _deleteTrip(context, trip);
  }

  Future<void> _deleteTrip(BuildContext context, TripSummary trip) async {
    if (_deletingTripIds.contains(trip.tripId)) return;
    setState(() => _deletingTripIds.add(trip.tripId));
    try {
      await ref.read(tripRepositoryProvider).deleteTrip(trip.tripId);
      if (!mounted) return;
      setState(() => _hiddenTripIds.add(trip.tripId));
      ref.invalidate(myTripsProvider);
      HapticFeedback.mediumImpact();
    } on Exception {
      if (!context.mounted) return;
      showAppError(
        context,
        '刪除「${trip.displayTitle}」失敗，請稍後再試',
        onRetry: () => unawaited(_deleteTrip(context, trip)),
      );
    } finally {
      if (mounted) {
        setState(() => _deletingTripIds.remove(trip.tripId));
      }
    }
  }
}

enum _TripListAction { share, collab, health, exportJson, archive, delete }

/// 空清單 hero 文案。
class _EmptyHero extends StatelessWidget {
  const _EmptyHero();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 外層 SliverFillRemaining 已提供捲動(空清單仍可下拉更新),此處只給置頂內容。
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          TpSpacing.s4,
          TpSpacing.s2,
          TpSpacing.s4,
          TpSpacing.s4,
        ),
        child: ClipRRect(
          key: const ValueKey('trips-empty-state'),
          borderRadius: BorderRadius.circular(TpRadius.hero),
          child: DecoratedBox(
            decoration: BoxDecoration(color: scheme.surface),
            child: DecoratedBox(
              decoration: BoxDecoration(color: scheme.heroSurface),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  TpSpacing.s6,
                  40,
                  TpSpacing.s6,
                  TpSpacing.s8,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ExcludeSemantics(
                      child: SizedBox(
                        key: const ValueKey('trips-empty-art'),
                        height: 120,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            const TpBrandRings(size: 120),
                            Icon(
                              CupertinoIcons.calendar,
                              size: 36,
                              color: scheme.onPrimaryContainer,
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: TpSpacing.s5),
                    Semantics(
                      header: true,
                      child: Text(
                        '尚無行程',
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    const SizedBox(height: TpSpacing.s2),
                    Text(
                      '建立第一趟旅程，開始規劃你的旅行。',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: TpSpacing.s5),
                    Center(
                      child: FilledButton.icon(
                        key: const ValueKey('trips-empty-create'),
                        onPressed: () => context.push('/new-trip'),
                        icon: const Icon(CupertinoIcons.add),
                        label: const Text('建立行程'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 載入失敗：文案 + 重試按鈕。
class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      key: const ValueKey('trips-error-state'),
      liveRegion: true,
      label: '行程清單載入失敗',
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('載入失敗', style: theme.textTheme.titleMedium),
            const SizedBox(height: TpSpacing.s2),
            Text(
              '無法取得行程清單，請檢查網路後再試一次。',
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

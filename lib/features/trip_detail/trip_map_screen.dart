import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/right_pane.dart';
import '../../api/providers.dart';
import '../../app/app_feedback.dart';
import '../../app/app_loading_skeleton.dart';
import '../../app/error_message.dart';
import '../../models/day.dart';
import '../../models/entry.dart';
import '../../models/poi_type.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_activity_indicator.dart';
import '../../ui/tp_bottom_accessory.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_horizontal_selector.dart';
import '../../ui/tp_root_scaffold.dart';
import '../map/map_adapter.dart';
import '../map/google_maps_external_launcher.dart';
import '../map/map_location.dart';
import '../map/map_style.dart';
import '../map/map_type_button.dart';
import '../trips/trip_title_button.dart';
import '../../app/my_trips.dart';
import 'google_poi_accessory_card.dart';
import 'selected_day_provider.dart';
import 'trip_days_lookup.dart';
import 'trip_providers.dart';
import '../../models/display_format.dart';

/// 行程地圖：Header 行程 action + 全部／DAY selector ＋ 地圖 adapter ＋ 底部 entry cards。
class TripMapScreen extends ConsumerStatefulWidget {
  const TripMapScreen({
    super.key,
    required this.tripId,
    this.initialEntryId,
    this.initialDayNum,
    this.mapBuilder,
    this.locationService,
    this.locationSettingsOpener,
    this.onTripSelected,
    this.onActiveDayChanged,
    this.externalLauncher = const GoogleMapsExternalLauncher(),
    this.embedded = false,
  });

  final String tripId;

  /// 初始聚焦的停留點 id，用於 `/trip/:tripId/stop/:entryId/map` deep link。
  final int? initialEntryId;

  /// 初始顯示天數，用於 timeline / map 互切時保留 DAY。
  final int? initialDayNum;

  /// 測試注入點：production 為原生 Google Maps，widget test 傳入假 renderer。
  final TripMapCanvasBuilder? mapBuilder;

  /// 測試注入點：production 用 geolocator，widget test 傳入 fake。
  final TripMapLocationService? locationService;

  /// 測試注入點：production 開啟系統設定，widget test 驗證目標與失敗回饋。
  final Future<bool> Function(TripMapLocationSettingsTarget)?
  locationSettingsOpener;

  final ValueChanged<String>? onTripSelected;
  final ValueChanged<int?>? onActiveDayChanged;
  final GoogleMapsExternalLauncher externalLauncher;

  /// 只畫時間軸目前那天的標記與路線，不帶標題列、日期與控制項，也不改共用的選取日。
  final bool embedded;

  @override
  ConsumerState<TripMapScreen> createState() => _TripMapScreenState();
}

class _TripMapScreenState extends ConsumerState<TripMapScreen> {
  SelectedDay? _displaySelection;
  SelectedDay? _viewStartSelection;
  SelectedDay? _lastObservedShared;
  TripDaysIndex? _lastIndex;

  @override
  void initState() {
    super.initState();
    _lastObservedShared = ref.read(selectedDayProvider);
  }

  @override
  void didUpdateWidget(covariant TripMapScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tripId != widget.tripId ||
        oldWidget.initialDayNum != widget.initialDayNum ||
        oldWidget.initialEntryId != widget.initialEntryId) {
      _displaySelection = null;
      _viewStartSelection = null;
      _lastObservedShared = ref.read(selectedDayProvider);
      _lastIndex = null;
    }
  }

  void _publishSelectedDay(int? dayNum) {
    final selection = dayNum == null
        ? SelectedAllDays(tripId: widget.tripId)
        : SelectedTripDay(tripId: widget.tripId, dayNum: dayNum);
    _displaySelection = selection;
    _viewStartSelection = selection;
    if (TickerMode.valuesOf(context).enabled) _lastObservedShared = selection;
    ref.read(selectedDayProvider.notifier).publish(context, selection);
  }

  @override
  Widget build(BuildContext context) {
    final isActiveBranch = TickerMode.valuesOf(context).enabled;
    final shared = ref.watch(selectedDayProvider);
    final daysAsync = ref.watch(tripDaysIndexProvider(widget.tripId));
    final index = switch (daysAsync) {
      AsyncData(:final value) => value,
      _ => _lastIndex,
    };
    if (index != null) {
      _lastIndex = index;
      _displaySelection ??= ref
          .read(selectedDayProvider.notifier)
          .resolveInitial(
            tripId: widget.tripId,
            index: index,
            routeDayNum: widget.initialDayNum,
            entryId: widget.initialEntryId,
            allowAll: !widget.embedded,
          );
      _viewStartSelection ??= _displaySelection;
      if (isActiveBranch && shared != _lastObservedShared) {
        _lastObservedShared = shared;
        final sharedDay = shared.dayNumFor(widget.tripId);
        if (_displaySelection is! SelectedAllDays &&
            sharedDay != null &&
            index.days.any((day) => day.dayNum == sharedDay)) {
          _displaySelection = shared;
          _viewStartSelection = shared;
        }
      }
    }
    final trips = switch (ref.watch(myTripsProvider)) {
      AsyncData(:final value) => value,
      _ => const <TripSummary>[],
    };
    final currentTrip = _findTripSummary(trips, widget.tripId);
    final detail = switch (ref.watch(tripDetailProvider(widget.tripId))) {
      AsyncData(:final value) => value,
      _ => null,
    };
    final isDark = Theme.of(context).brightness == Brightness.dark;
    Widget mapView(TripDaysIndex index) => _TripMapView(
      tripId: widget.tripId,
      index: index,
      initialEntryId: widget.initialEntryId,
      initialSelection: _viewStartSelection,
      mapBuilder: widget.mapBuilder,
      locationService: widget.locationService,
      locationSettingsOpener: widget.locationSettingsOpener,
      externalLauncher: widget.externalLauncher,
      embedded: widget.embedded,
      onActiveDayChanged: (dayNum) {
        if (widget.embedded) return;
        _publishSelectedDay(dayNum);
        widget.onActiveDayChanged?.call(dayNum);
      },
    );
    final content = Stack(
      children: [
        Positioned.fill(
          child: daysAsync.when(
            skipError: false,
            skipLoadingOnReload: false,
            data: mapView,
            loading: () => switch (_lastIndex) {
              final TripDaysIndex index => mapView(index),
              null when widget.embedded => ColoredBox(
                color: Theme.of(context).colorScheme.surface,
              ),
              null => const AppListLoadingSkeleton(),
            },
            error: (error, stackTrace) => switch (_lastIndex) {
              final TripDaysIndex index => mapView(index),
              null => ColoredBox(color: Theme.of(context).colorScheme.surface),
            },
          ),
        ),
        if (daysAsync.hasError && !widget.embedded)
          Center(
            child: Material(
              color: Theme.of(context).colorScheme.surface,
              borderRadius: BorderRadius.circular(TpSpacing.s3),
              child: Padding(
                padding: const EdgeInsets.all(TpSpacing.s6),
                child: Semantics(
                  liveRegion: true,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('無法載入日期', textAlign: TextAlign.center),
                      TextButton(
                        onPressed: () => unawaited(
                          ref
                              .read(tripDaysRetryProvider(widget.tripId))
                              .retry(),
                        ),
                        child: const Text('重試'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (widget.embedded) {
      return TpMediaBackdropScope(onMedia: true, child: content);
    }
    return AnnotatedRegion<SystemUiOverlayStyle>(
      key: const ValueKey('trip-map-status-style'),
      value: (isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: Colors.transparent),
      // 地圖是媒體背景:整個畫面(header、帶狀遮蔽、POI accessory)在此宣告一次。
      child: TpMediaBackdropScope(
        onMedia: true,
        child: TpRootScaffold(
          header: TpRootHeaderConfig(
            titleMode: TpRootTitleMode.capsule,
            title: TripTitleButton(
              key: const ValueKey('trip-map-trip-picker'),
              currentTripId: widget.tripId,
              currentTitle: tripDisplayTitle(
                detail: detail,
                summary: currentTrip,
              ),
              trips: trips,
              onSelected: (selectedTripId) {
                if (widget.onTripSelected != null) {
                  widget.onTripSelected!(selectedTripId);
                  return;
                }
                context.go('/trips/${Uri.encodeComponent(selectedTripId)}/map');
              },
            ),
          ),
          body: content,
        ),
      ),
    );
  }
}

TripSummary? _findTripSummary(List<TripSummary> trips, String tripId) {
  for (final trip in trips) {
    if (trip.tripId == tripId) return trip;
  }
  return null;
}

class _MapNotice extends StatelessWidget {
  const _MapNotice({required this.message, this.action});

  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final action = this.action;
    return TpNavigationGlassTitleSurface(
      padding: EdgeInsetsDirectional.only(
        start: TpSpacing.s4,
        end: action == null ? TpSpacing.s4 : TpSpacing.s1,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TpSpacing.s2),
              child: Text(
                message,
                textAlign: action == null ? TextAlign.center : null,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: tpBarForeground(context),
                ),
              ),
            ),
          ),
          if (action != null) ...[const SizedBox(width: TpSpacing.s3), action],
        ],
      ),
    );
  }
}

class _RouteLoadingNotice extends StatelessWidget {
  const _RouteLoadingNotice();

  @override
  Widget build(BuildContext context) {
    final foreground = tpBarForeground(context);
    return Semantics(
      label: '路線載入中',
      liveRegion: true,
      child: TpNavigationGlassTitleSurface(
        padding: EdgeInsets.zero,
        child: SizedBox.square(
          dimension: TpSpacing.tapMin,
          child: Center(child: TpActivityIndicator(color: foreground)),
        ),
      ),
    );
  }
}

/// 單一地圖停留點：無座標時仍保留在水平 POI pages。
class _MapStop {
  const _MapStop({
    required this.dayIndex,
    required this.dayNum,
    required this.entry,
    this.point,
  });

  final int dayIndex;
  final int dayNum;
  final TimelineEntry entry;
  final TripMapPoint? point;

  /// 以 dayNum 取色（非陣列 index）—— 對齊 web，天數有缺口也不會配色錯位。
  Color get color => dayPinColor(dayNum);
}

/// 已取得幾何的路段。只存幾何與所屬日／端點，樣式留到 build 時依聚焦點推導。
class _RouteSegment {
  const _RouteSegment({
    required this.id,
    required this.points,
    required this.dayNum,
    required this.fromEntryId,
    required this.toEntryId,
  });

  final String id;
  final List<TripMapPoint> points;
  final int dayNum;
  final int fromEntryId;
  final int toEntryId;
}

class _TripMapView extends ConsumerStatefulWidget {
  const _TripMapView({
    required this.tripId,
    required this.index,
    this.initialEntryId,
    this.initialSelection,
    this.mapBuilder,
    this.locationService,
    this.locationSettingsOpener,
    required this.externalLauncher,
    required this.embedded,
    required this.onActiveDayChanged,
  });

  final String tripId;
  final TripDaysIndex index;
  final int? initialEntryId;
  final SelectedDay? initialSelection;
  final TripMapCanvasBuilder? mapBuilder;
  final TripMapLocationService? locationService;
  final Future<bool> Function(TripMapLocationSettingsTarget)?
  locationSettingsOpener;
  final GoogleMapsExternalLauncher externalLauncher;
  final bool embedded;
  final ValueChanged<int?> onActiveDayChanged;

  @override
  ConsumerState<_TripMapView> createState() => _TripMapViewState();
}

class _TripMapViewState extends ConsumerState<_TripMapView> {
  static const _focusZoom = 13.0;
  static const _maxFitZoom = 15.0;

  final TripMapController _mapController = TripMapController();
  late final PageController _pageController;
  final _cardsController = ScrollController();
  var _showsCards = false;
  TripMapTilePreset _tilePreset = kTripMapTilePresets.first;
  TripMapPoint? _userLocation;
  bool _locating = false;
  int? _activeEntryId;
  int? _previewEntryId;
  GoogleMapPoiSelection? _selectedGooglePoi;

  /// 編號徽章直徑；整張卡才是點擊區（≥44pt 高）。
  static const _badgeSize = 32.0;

  double get _poiAccessoryHeight {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    final additionalHeight = ((scale - 1) * 120).clamp(0.0, 220.0);
    // Google POI 卡有兩列（名稱＋開啟按鈕），行程 POI 卡是精簡單行。
    final base = _selectedGooglePoi == null
        ? TpBottomAccessory.compactHeight
        : TpBottomAccessory.height;
    return base + additionalHeight;
  }

  double get _daySelectorHeight =>
      TpHorizontalSelector.preferredHeight(context);

  double get _controlsTop => widget.embedded
      ? MediaQuery.paddingOf(context).top + TpSpacing.s4
      : TpRootGeometry.headerBottom(context) +
            TpSpacing.s2 +
            _daySelectorHeight +
            TpSpacing.s2;

  double _mapBottomPadding({required bool hasAccessory}) =>
      (hasAccessory ? _poiAccessoryHeight : 0) +
      TpRootTabGeometry.clearance(context) +
      TpSpacing.s6;

  static const _controlsLength = TpSpacing.tapMin * 2;

  Axis _controlsAxis({required bool hasAccessory}) =>
      _controlsTop + _controlsLength <=
          MediaQuery.sizeOf(context).height -
              _mapBottomPadding(hasAccessory: hasAccessory)
      ? Axis.vertical
      : Axis.horizontal;

  Size _controlsSize({required bool hasAccessory}) => widget.embedded
      ? Size.zero
      : switch (_controlsAxis(hasAccessory: hasAccessory)) {
          Axis.vertical => const Size(TpSpacing.tapMin, _controlsLength),
          Axis.horizontal => const Size(
            _controlsLength + TpToolbarActionGroup.innerGap,
            TpSpacing.tapMin,
          ),
        };

  EdgeInsets _mapPadding({required bool hasAccessory}) => EdgeInsets.fromLTRB(
    TpSpacing.s10,
    _controlsTop +
        _controlsSize(hasAccessory: hasAccessory).height +
        TpSpacing.s4,
    TpSpacing.s10,
    _mapBottomPadding(hasAccessory: hasAccessory),
  );

  /// 0 = 全部；i = 第 i 日（widget.index.days[i - 1]）。
  int _selectedTabIndex = 0;
  late List<List<_MapStop>> _stopsByDay;

  /// fitCamera/move 只能在地圖 render 後呼叫。
  bool _mapIsReady = false;

  bool _initialFocusApplied = false;
  List<_RouteSegment> _routeSegments = const [];
  bool _loadingRoutes = false;
  String? _routeError;
  int _routeLoadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _stopsByDay = _extractStops();
    _selectedTabIndex = _initialTabIndex();
    final initialStops = _stopsForTab(_selectedTabIndex);
    final initialPage = _initialStopPage(initialStops);
    _previewEntryId = initialStops.isEmpty
        ? null
        : initialStops[initialPage].entry.id;
    _activeEntryId = widget.initialEntryId == _previewEntryId
        ? _previewEntryId
        : null;
    _pageController = PageController(
      viewportFraction: 0.74,
      initialPage: initialPage,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onActiveDayChanged(_dayNumForTab(_selectedTabIndex));
      unawaited(_loadRoutes());
    });
  }

  static const _cardGap = 10.0;

  double get _cardWidth => math.min(
    MediaQuery.textScalerOf(context).scale(30) * 10,
    MediaQuery.sizeOf(context).width / 2,
  );

  double _cardOffset(int index) => math.min(
    index * (_cardWidth + _cardGap),
    _cardsController.position.maxScrollExtent,
  );

  void _jumpToStop(int index) {
    if (_pageController.hasClients) _pageController.jumpToPage(index);
    if (_cardsController.hasClients) {
      _cardsController.jumpTo(_cardOffset(index));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final layout = AppRightPaneScope.maybeOf(context)?.layout;
    final showsCards = layout != null && layout != AppPaneLayout.compact;
    if (showsCards == _showsCards) return;
    _showsCards = showsCards;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = _stopsForTab(
        _selectedTabIndex,
      ).indexWhere((stop) => stop.entry.id == _previewEntryId);
      if (index >= 0) _jumpToStop(index);
    });
  }

  @override
  void didUpdateWidget(covariant _TripMapView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.index, widget.index)) {
      _stopsByDay = _extractStops();
    }
    final selectedDayNum = _selectedTabIndex == 0
        ? null
        : oldWidget.index.days.elementAtOrNull(_selectedTabIndex - 1)?.dayNum;
    final selectionChanged =
        oldWidget.initialSelection != widget.initialSelection &&
        (widget.initialSelection is SelectedAllDays
            ? _selectedTabIndex != 0
            : selectedDayNum !=
                  widget.initialSelection.dayNumFor(widget.tripId));
    final refocus =
        oldWidget.tripId != widget.tripId ||
        oldWidget.initialEntryId != widget.initialEntryId ||
        selectionChanged;
    if (refocus || !identical(oldWidget.index, widget.index)) {
      var page = 0;
      if (refocus) {
        _selectedTabIndex = _initialTabIndex();
        final stops = _stopsForTab(_selectedTabIndex);
        page = _initialStopPage(stops);
        _previewEntryId = stops.isEmpty ? null : stops[page].entry.id;
        _activeEntryId = widget.initialEntryId == _previewEntryId
            ? _previewEntryId
            : null;
        _selectedGooglePoi = null;
        _initialFocusApplied = false;
      } else {
        // 索引屬於舊清單；fresh 重排時以 dayNum 與 entryId 保留有效選取。
        final dayNum = _selectedTabIndex == 0
            ? null
            : oldWidget.index.days
                  .elementAtOrNull(_selectedTabIndex - 1)
                  ?.dayNum;
        final dayIndex = widget.index.days.indexWhere(
          (day) => day.dayNum == dayNum,
        );
        _selectedTabIndex = dayNum == null
            ? 0
            : dayIndex < 0
            ? _initialTabIndex()
            : dayIndex + 1;
        final stops = _stopsForTab(_selectedTabIndex);
        final previewIndex = stops.indexWhere(
          (stop) => stop.entry.id == _previewEntryId,
        );
        page = previewIndex < 0 ? 0 : previewIndex;
        _previewEntryId = stops.isEmpty ? null : stops[page].entry.id;
        if (!stops.any((stop) => stop.entry.id == _activeEntryId)) {
          _activeEntryId = null;
        }
      }
      unawaited(_loadRoutes());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.onActiveDayChanged(_dayNumForTab(_selectedTabIndex));
        _jumpToStop(page);
        if (refocus && _mapIsReady) _applyInitialFocus();
      });
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _cardsController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  /// 所有 entries 都是 POI page 的資料來源。
  List<List<_MapStop>> _extractStops() {
    return [
      for (final (dayIndex, day) in widget.index.days.indexed)
        _extractDayStops(dayIndex, day),
    ];
  }

  List<_MapStop> _extractDayStops(int dayIndex, TripDay day) {
    return [
      for (final entry in widget.index.entriesForDay(day.dayNum))
        _MapStop(
          dayIndex: dayIndex,
          dayNum: day.dayNum,
          entry: entry,
          point: switch ((entry.master?.lat, entry.master?.lng)) {
            (final double lat, final double lng) => TripMapPoint(lat, lng),
            _ => null,
          },
        ),
    ];
  }

  List<List<_MapStop>> get _pinsByDay => [
    for (final stops in _stopsByDay)
      [
        for (final stop in stops)
          if (stop.point != null) stop,
      ],
  ];

  List<_MapStop> _stopsForTab(int tabIndex) {
    final stopsByDay = _stopsByDay;
    if (tabIndex == 0) {
      return [for (final dayStops in stopsByDay) ...dayStops];
    }
    return stopsByDay[tabIndex - 1];
  }

  List<_MapStop> _pinsForTab(int tabIndex) {
    final pinsByDay = _pinsByDay;
    if (tabIndex == 0) {
      return [for (final dayPins in pinsByDay) ...dayPins];
    }
    return pinsByDay[tabIndex - 1];
  }

  int _initialTabIndex() {
    if (widget.initialSelection is SelectedAllDays) return 0;
    final initialDayNum = widget.initialSelection.dayNumFor(widget.tripId);
    if (initialDayNum != null) {
      final index = widget.index.days.indexWhere(
        (day) => day.dayNum == initialDayNum,
      );
      if (index >= 0) return index + 1;
    }
    return widget.index.days.isEmpty ? 0 : 1;
  }

  int? _dayNumForTab(int tabIndex) =>
      tabIndex == 0 ? null : widget.index.days[tabIndex - 1].dayNum;

  int _initialStopPage(List<_MapStop> stops) {
    final entryId = widget.initialEntryId;
    if (entryId == null) return 0;
    final index = stops.indexWhere((stop) => stop.entry.id == entryId);
    return index < 0 ? 0 : index;
  }

  _MapStop? _initialStop() {
    final entryId = widget.initialEntryId;
    if (entryId == null) return null;
    for (final stop in _stopsForTab(_selectedTabIndex)) {
      if (stop.entry.id == entryId) return stop;
    }
    return null;
  }

  void _selectTab(int tabIndex) {
    final stops = _stopsForTab(tabIndex);
    setState(() {
      _selectedTabIndex = tabIndex;
      _previewEntryId = stops.firstOrNull?.entry.id;
      _activeEntryId = null;
      _selectedGooglePoi = null;
    });
    widget.onActiveDayChanged(_dayNumForTab(tabIndex));
    _jumpToStop(0);
    _focusDay(_pinsForTab(tabIndex));
    unawaited(_loadRoutes());
  }

  List<(_MapStop, _MapStop)> _routePairsForTab(int tabIndex) {
    final days = tabIndex == 0 ? _pinsByDay : [_pinsByDay[tabIndex - 1]];
    return [
      for (final pins in days)
        for (var index = 0; index + 1 < pins.length; index++)
          (pins[index], pins[index + 1]),
    ];
  }

  Future<void> _loadRoutes() async {
    final generation = ++_routeLoadGeneration;
    final pairs = _routePairsForTab(_selectedTabIndex);
    if (pairs.isEmpty) {
      if (mounted) {
        setState(() {
          _routeSegments = const [];
          _loadingRoutes = false;
          _routeError = null;
        });
      }
      return;
    }
    setState(() {
      _routeSegments = const [];
      _loadingRoutes = true;
      _routeError = null;
    });
    String? routeError;
    final repository = ref.read(mapRepositoryProvider);
    final segments = await Future.wait([
      for (final (index, pair) in pairs.indexed)
        () async {
          try {
            final result = await repository.fetchRoute(
              fromLat: pair.$1.point!.latitude,
              fromLng: pair.$1.point!.longitude,
              toLat: pair.$2.point!.latitude,
              toLng: pair.$2.point!.longitude,
            );
            if (result.polyline.length < 2) return null;
            return _RouteSegment(
              id: 'day-route-$index',
              points: [
                for (final point in result.polyline)
                  TripMapPoint(point.lat, point.lng),
              ],
              dayNum: pair.$1.dayNum,
              fromEntryId: pair.$1.entry.id,
              toEntryId: pair.$2.entry.id,
            );
          } catch (error) {
            // 單段失敗只略過該段（spec：保留 marker／卡片）。這裡必須攔下 Error
            // 而不只是 Exception —— Future.wait 是 fail-fast，漏出去會讓整趟路線
            // 全滅且 _loadingRoutes 永遠卡在 true。
            routeError = mapsQuotaMessage(error) ?? routeError;
            return null;
          }
        }(),
    ]);
    if (!mounted || generation != _routeLoadGeneration) return;
    setState(() {
      _routeSegments = segments.whereType<_RouteSegment>().toList();
      _loadingRoutes = false;
      _routeError = routeError;
    });
  }

  /// 只存幾何，樣式在此依目前聚焦點推導 —— 換聚焦不必重打 /route。
  List<TripMapRoute> _buildRoutes() {
    return [
      for (final segment in _routeSegments)
        () {
          final style = tripMapRouteStyle(
            dayNum: segment.dayNum,
            isActive:
                _activeEntryId == segment.fromEntryId ||
                _activeEntryId == segment.toEntryId,
          );
          return TripMapRoute(
            id: segment.id,
            points: segment.points,
            color: style.color,
            strokeWidth: style.strokeWidth,
            opacity: style.opacity,
            dashed: style.dashed,
          );
        }(),
    ];
  }

  TripMapPoint? _centerForPins(List<_MapStop> pins) {
    if (pins.isEmpty) return null;
    return TripMapPoint(
      pins.map((pin) => pin.point!.latitude).reduce((a, b) => a + b) /
          pins.length,
      pins.map((pin) => pin.point!.longitude).reduce((a, b) => a + b) /
          pins.length,
    );
  }

  void _focusDay(List<_MapStop> pins) {
    if (!_mapIsReady || pins.isEmpty) return;
    if (pins.length == 1) {
      _focusStop(pins.single);
      return;
    }
    unawaited(
      _mapController.fitPoints(
        [for (final pin in pins) pin.point!],
        padding: _mapPadding(hasAccessory: !widget.embedded),
        maxZoom: _maxFitZoom,
      ),
    );
  }

  void _focusStop(_MapStop stop) {
    final point = stop.point;
    if (!_mapIsReady || point == null) return;
    _mapController.move(point, _focusZoom);
  }

  void _selectStop(_MapStop stop, {bool animatePage = false}) {
    if (_activeEntryId != stop.entry.id ||
        _previewEntryId != stop.entry.id ||
        _selectedGooglePoi != null) {
      setState(() {
        _activeEntryId = stop.entry.id;
        _previewEntryId = stop.entry.id;
        _selectedGooglePoi = null;
      });
    }
    if (animatePage) {
      final index = _stopsForTab(
        _selectedTabIndex,
      ).indexWhere((candidate) => candidate.entry.id == stop.entry.id);
      if (index >= 0 && _cardsController.hasClients) {
        unawaited(
          _cardsController.animateTo(
            _cardOffset(index),
            duration: TpMotion.resolve(context, TpMotion.normal),
            curve: TpMotion.appleEase,
          ),
        );
      }
      if (index >= 0 && _pageController.hasClients) {
        unawaited(
          _pageController.animateToPage(
            index,
            duration: TpMotion.resolve(context, TpMotion.normal),
            curve: TpMotion.appleEase,
          ),
        );
      }
    }
    _focusStop(stop);
  }

  void _previewStop(_MapStop stop) {
    if (_previewEntryId == stop.entry.id && _selectedGooglePoi == null) {
      return;
    }
    setState(() {
      _activeEntryId = stop.entry.id;
      _previewEntryId = stop.entry.id;
      _selectedGooglePoi = null;
    });
    _focusStop(stop);
  }

  void _selectGooglePoi(GoogleMapPoiSelection selection) {
    if (_selectedGooglePoi == selection) return;
    setState(() => _selectedGooglePoi = selection);
  }

  void _clearGooglePoi() {
    if (_selectedGooglePoi == null) return;
    setState(() => _selectedGooglePoi = null);
  }

  Future<void> _openGooglePoi(GoogleMapPoiSelection selection) async {
    try {
      if (await widget.externalLauncher.open(selection)) return;
    } catch (_) {
      // The same visible recovery applies to false and platform failures.
    }
    if (mounted) showAppError(context, '無法開啟 Google 地圖，請稍後再試');
  }

  Future<void> _locateMe() async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final service =
          widget.locationService ?? const GeolocatorTripMapLocationService();
      final point = await service.currentLocation();
      if (!mounted) return;
      setState(() => _userLocation = point);
      _mapController.move(point, 15);
    } on TripMapLocationException catch (error) {
      if (!mounted) return;
      _showLocationError(error);
    } on Exception {
      if (!mounted) return;
      _showLocationError(const TripMapLocationException('無法取得目前位置，請稍後重試'));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _showLocationError(TripMapLocationException error) {
    final settingsTarget = error.settingsTarget;
    showAppError(
      context,
      error.message,
      onRetry: settingsTarget == null
          ? _locateMe
          : () => unawaited(_openLocationSettings(settingsTarget)),
      retryLabel: settingsTarget == null ? '重試' : '開啟設定',
    );
  }

  Future<void> _openLocationSettings(
    TripMapLocationSettingsTarget target,
  ) async {
    final opener = widget.locationSettingsOpener ?? openTripMapLocationSettings;
    try {
      if (await opener(target)) return;
    } catch (_) {
      // False and platform failures share one persistent recovery state.
    }
    if (!mounted) return;
    showAppError(
      context,
      '無法自動開啟設定，請手動前往系統「設定」允許定位',
      onRetry: () => unawaited(_openLocationSettings(target)),
    );
  }

  void _handleMapReady() {
    _mapIsReady = true;
    _applyInitialFocus();
  }

  void _applyInitialFocus() {
    if (_initialFocusApplied || !_mapIsReady) return;
    _initialFocusApplied = true;
    final stop = _initialStop();
    if (stop != null) {
      _focusStop(stop);
      return;
    }
    _focusDay(_pinsForTab(_selectedTabIndex));
  }

  @override
  Widget build(BuildContext context) {
    final allPins = _pinsForTab(0);
    final visiblePins = _pinsForTab(_selectedTabIndex);
    final visibleStops = _stopsForTab(_selectedTabIndex);
    return _buildMap(allPins, visiblePins, visibleStops);
  }

  Widget _buildMap(
    List<_MapStop> allPins,
    List<_MapStop> visiblePins,
    List<_MapStop> visibleStops,
  ) {
    final initialCenter =
        _centerForPins(visiblePins) ?? allPins.firstOrNull?.point;
    final hasAccessory =
        !widget.embedded &&
        (visibleStops.isNotEmpty || _selectedGooglePoi != null);
    final noticeTop = _controlsTop;
    final controlsSize = _controlsSize(hasAccessory: hasAccessory);
    return Stack(
      children: [
        Positioned.fill(
          child: buildTripMapCanvas(
            TripMapCanvasConfig(
              controller: _mapController,
              tilePreset: _tilePreset,
              initialFitPoints: const [],
              initialCenter: initialCenter,
              initialZoom: _focusZoom,
              initialPadding: _mapPadding(hasAccessory: hasAccessory),
              onMapReady: _handleMapReady,
              onTap: (_) => _clearGooglePoi(),
              onGooglePoiSelected: widget.embedded ? null : _selectGooglePoi,
              routes: _buildRoutes(),
              clusterMarkers: visiblePins.length >= 12,
              markers: [
                for (final pin in visiblePins)
                  _buildMarker(
                    pin,
                    number:
                        visibleStops.indexWhere(
                          (stop) => stop.entry.id == pin.entry.id,
                        ) +
                        1,
                  ),
                if (_userLocation != null)
                  buildTripMapUserLocationMarker(
                    point: _userLocation!,
                    id: 'trip-map-user-location',
                  ),
              ],
            ),
            builder: widget.mapBuilder,
          ),
        ),
        if (_loadingRoutes)
          Positioned(
            top: noticeTop,
            left: TpSpacing.s4,
            child: const _RouteLoadingNotice(),
          )
        else if (_routeError != null)
          Positioned(
            top: noticeTop,
            left: TpSpacing.s4,
            right: TpSpacing.s4 + controlsSize.width + TpSpacing.s2,
            child: Semantics(
              key: const ValueKey('trip-map-route-error'),
              liveRegion: true,
              container: true,
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _MapNotice(
                  message: _routeError!,
                  action: TextButton(
                    key: const ValueKey('trip-map-route-retry'),

                    onPressed: () => unawaited(_loadRoutes()),
                    child: const Text('重試'),
                  ),
                ),
              ),
            ),
          ),
        if (!widget.embedded)
          Positioned(
            top: TpRootGeometry.headerBottom(context) + TpSpacing.s2,
            left: TpSpacing.s3,
            right: TpSpacing.s3,
            child: TpHorizontalSelector<int>(
              semanticLabel: '行程日期',
              key: const ValueKey('trip-map-day-selector'),
              value: _selectedTabIndex,
              options: [
                TpScopeOption(
                  value: 0,
                  label: '全部',
                  semanticsLabel: '全部，共 ${widget.index.days.length} 天',
                ),
                for (final (index, day) in widget.index.days.indexed)
                  TpScopeOption(
                    value: index + 1,
                    label: dayLabel(day.dayNum),
                    semanticsLabel:
                        '第 ${day.dayNum} 天，共 ${widget.index.days.length} 天',
                    key: ValueKey('trip-map-day-${day.dayNum}'),
                  ),
              ],
              onSelected: _selectTab,
            ),
          ),
        if (!widget.embedded)
          Positioned(
            top: noticeTop,
            right: TpSpacing.s4,
            child: TpToolbarActionGroup(
              direction: _controlsAxis(hasAccessory: hasAccessory),
              children: [
                TripMapTypeButton(
                  key: const ValueKey('trip-map-type-button'),
                  selected: _tilePreset,
                  onSelected: (preset) => setState(() => _tilePreset = preset),
                ),
                TripMapLocateButton(
                  key: const ValueKey('trip-map-locate-button'),
                  locating: _locating,
                  onPressed: _locateMe,
                ),
              ],
            ),
          ),
        if (visiblePins.isEmpty)
          Positioned(
            top: noticeTop + controlsSize.height + TpSpacing.s4,
            left: TpSpacing.s4,
            right: TpSpacing.s4,
            child: IgnorePointer(
              child: Center(
                heightFactor: 1,
                child: _MapNotice(message: '此範圍尚無地點座標'),
              ),
            ),
          ),
        if (hasAccessory) _buildPoiAccessory(visibleStops),
      ],
    );
  }

  TripMapMarker _buildMarker(_MapStop pin, {required int number}) {
    // 白底圓形 chip + 日別色外圈／數字；聚焦點改 adaptive app tint 填底並放大。
    final style = tripMapMarkerStyle(
      dayColor: pin.color,
      focusColor: Theme.of(context).colorScheme.tintFill,
      isFocused: pin.entry.id == _activeEntryId,
    );
    return TripMapMarker(
      id: 'map-pin-${pin.entry.id}',
      point: pin.point!,
      color: pin.color,
      style: style,
      title: '$number. ${pin.entry.title}',
      snippet: dayLabel(pin.dayNum),
      glyph: '$number',
      onTap: () => _selectStop(pin, animatePage: true),
      zIndex: _activeEntryId == pin.entry.id ? 1000 : 100 - pin.dayIndex,
    );
  }

  Widget _buildStopCards(List<_MapStop> stops) => Positioned(
    key: const ValueKey('trip-map-poi-drawer'),
    left: 0,
    right: 0,
    bottom: _accessoryBottom,
    height: _poiAccessoryHeight,
    child: ListView.separated(
      key: const ValueKey('trip-map-stop-cards'),
      controller: _cardsController,
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s3),
      itemCount: stops.length,
      separatorBuilder: (_, _) => const SizedBox(width: _cardGap),
      itemBuilder: (context, index) => SizedBox(
        width: _cardWidth,
        child: TpGlassSurface(
          platformViewBackdrop: TpMediaBackdropScope.of(context),
          borderRadius: const BorderRadius.all(Radius.circular(TpSpacing.s7)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s2),
            child: _buildEntryCard(
              context,
              stops[index],
              index: index,
              total: stops.length,
            ),
          ),
        ),
      ),
    ),
  );

  double get _accessoryBottom =>
      TpRootTabGeometry.clearance(context) + TpRootTabGeometry.bandExtraHeight;

  Widget _poiAccessoryContent(List<_MapStop> visibleStops) => AnimatedSwitcher(
    duration: TpMotion.resolve(context, TpMotion.fast),
    child: _selectedGooglePoi == null
        ? KeyedSubtree(
            key: const ValueKey('tripline-poi-accessory'),
            child: _buildTriplinePoiPager(visibleStops),
          )
        : GooglePoiAccessoryCard(
            key: const ValueKey('google-poi-accessory'),
            selection: _selectedGooglePoi!,
            onClose: _clearGooglePoi,
            onOpen: () => unawaited(_openGooglePoi(_selectedGooglePoi!)),
          ),
  );

  Widget _buildPoiAccessory(List<_MapStop> visibleStops) {
    if (_showsCards && _selectedGooglePoi == null && visibleStops.isNotEmpty) {
      return _buildStopCards(visibleStops);
    }
    if (_showsCards) {
      return Positioned(
        left: TpSpacing.s3,
        right: TpSpacing.s3,
        bottom: _accessoryBottom,
        height: _poiAccessoryHeight,
        child: Center(
          child: SizedBox(
            key: const ValueKey('trip-map-poi-drawer'),
            width: _cardWidth * 1.4,
            child: TpGlassSurface(
              platformViewBackdrop: TpMediaBackdropScope.of(context),
              borderRadius: const BorderRadius.all(
                Radius.circular(TpSpacing.s7),
              ),
              child: _poiAccessoryContent(visibleStops),
            ),
          ),
        ),
      );
    }
    return TpBottomAccessory(
      key: const ValueKey('trip-map-poi-drawer'),
      accessoryHeight: _poiAccessoryHeight,
      child: _poiAccessoryContent(visibleStops),
    );
  }

  Widget _buildTriplinePoiPager(List<_MapStop> visibleStops) {
    return visibleStops.isEmpty
        ? Center(
            child: Text(
              '此範圍尚無停留點',
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: tpBarForeground(context)),
            ),
          )
        // 不畫頁碼點與 N / M：位置由露出的下一張卡、編號徽章與 Semantics 表達。
        : PageView.builder(
            controller: _pageController,
            padEnds: false,
            pageSnapping: false,
            scrollDirection: Axis.horizontal,
            itemCount: visibleStops.length,
            onPageChanged: (index) => _previewStop(visibleStops[index]),
            itemBuilder: (context, index) => Stack(
              children: [
                Padding(
                  key: ValueKey(
                    'trip-map-poi-card-padding-${visibleStops[index].entry.id}',
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s2),
                  child: _buildEntryCard(
                    context,
                    visibleStops[index],
                    index: index,
                    total: visibleStops.length,
                  ),
                ),
                // 卡片之間的 0.5pt 分隔線；第一張卡前面不畫。
                if (index > 0)
                  Positioned(
                    left: 0,
                    top: TpSpacing.s4,
                    bottom: TpSpacing.s4,
                    child: SizedBox(
                      key: ValueKey(
                        'poi-divider-${visibleStops[index].entry.id}',
                      ),
                      width: 1,
                      child: ColoredBox(
                        color: tpBarForeground(context).withValues(alpha: 0.3),
                      ),
                    ),
                  ),
              ],
            ),
          );
  }

  Widget _buildEntryCard(
    BuildContext context,
    _MapStop stop, {
    required int index,
    required int total,
  }) {
    final theme = Theme.of(context);
    final startTime = (stop.entry.startTime ?? stop.entry.time)?.trim();
    final endTime = stop.entry.endTime?.trim();
    final timeLabel = startTime == null || startTime.isEmpty
        ? '時間未設定'
        : formatTimeRange(startTime, endTime);
    final isActive = _activeEntryId == stop.entry.id;
    final isPreview = _previewEntryId == stop.entry.id;
    final category = stop.entry.master?.category?.trim();
    final categoryLabel =
        poiCategoryLabel(
          category == null || category.isEmpty
              ? stop.entry.master?.type
              : category,
        ) ??
        (stop.point == null ? '尚無位置' : '未分類');
    // accessory host 是唯一玻璃表面，卡片本身完全透明（DESIGN §9.2）：
    // 目前卡（選取或預覽）只用前景表達——實心徽章與粗體標題，不填底色。
    final current = isActive || isPreview;
    // 卡片在媒體（地圖）上的玻璃裡：淺色模式也用白色前景，與深色一致。
    final primaryColor = tpBarForeground(context);
    final secondaryColor = tpBarSecondaryForeground(context);

    return KeyedSubtree(
      key: ValueKey(
        '${isActive
            ? 'active'
            : isPreview
            ? 'preview'
            : 'inactive'}-entry-card-${stop.entry.id}',
      ),
      child: Semantics(
        button: true,
        selected: isActive,
        label:
            '第 ${index + 1} 個，共 $total 個，${stop.entry.title}，$timeLabel，$categoryLabel',
        child: GestureDetector(
          onTap: () => _selectStop(stop),
          child: DecoratedBox(
            key: ValueKey('entry-card-${stop.entry.id}'),
            decoration: const BoxDecoration(
              borderRadius: BorderRadius.all(Radius.circular(20)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TpSpacing.s1,
                vertical: TpSpacing.s2,
              ),
              child: Row(
                children: [
                  Container(
                    key: ValueKey('poi-number-${stop.entry.id}'),
                    width: _badgeSize,
                    height: _badgeSize,
                    decoration: BoxDecoration(
                      color: current
                          ? stop.color
                          : stop.color.withValues(alpha: 0.16),
                      shape: BoxShape.circle,
                      border: current
                          ? null
                          : Border.all(
                              width: 1.5,
                              color: stop.color.withValues(alpha: 0.70),
                            ),
                    ),
                    alignment: Alignment.center,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${index + 1}',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: current
                              ? onDayPinColor(stop.color)
                              : primaryColor,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: TpSpacing.s2),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop.entry.title,
                          key: ValueKey('entry-card-title-${stop.entry.id}'),
                          // 緊湊的底部 accessory：高度是依 15／12pt 校準的（_poiAccessoryHeight），
                          // 這張卡維持原字級，不隨 titleMedium／bodySmall 上移。
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: primaryColor,
                            fontWeight: current
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                        ),
                        // 時間與類型併成一行（精簡單行版型）。
                        Text.rich(
                          key: ValueKey('entry-card-meta-${stop.entry.id}'),
                          TextSpan(
                            children: [
                              TextSpan(text: '$timeLabel · '),
                              TextSpan(
                                text: categoryLabel,
                                style: stop.point == null
                                    ? TextStyle(
                                        color: primaryColor,
                                        fontWeight: FontWeight.w600,
                                      )
                                    : null,
                              ),
                            ],
                          ),
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: secondaryColor,
                            fontWeight: FontWeight.w400,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../app/adaptive.dart' show appIsRegularSizeClass;
import '../../theme/tokens.dart';
import '../../ui/tp_button.dart';
import 'map_adapter.dart';

const _browseZoom = 14.0;
const _placeZoom = 17.0;
const _metersPerDegree = 111320.0;

/// 移動按鈕每次移動的畫面距離（pt）。
const _nudgePoints = 24.0;

double _longitudeScale(double latitude) =>
    math.max(0.01, math.cos(latitude * math.pi / 180).abs());

/// 兩點的距離（公尺）；只用在同一個城市內的近距離。
double mapPointDistance(TripMapPoint a, TripMapPoint b) {
  final north = (b.latitude - a.latitude) * _metersPerDegree;
  final east =
      (b.longitude - a.longitude) *
      _metersPerDegree *
      _longitudeScale(a.latitude);
  return math.sqrt(north * north + east * east);
}

/// 「北緯 26.21700，東經 127.71900」。
String mapPointLabel(TripMapPoint point) {
  String axis(double value, String positive, String negative) =>
      '${value < 0 ? negative : positive} ${value.abs().toStringAsFixed(5)}';
  return '${axis(point.latitude, '北緯', '南緯')}，'
      '${axis(point.longitude, '東經', '西經')}';
}

/// 用地圖中心決定位置：圖釘固定在中央，拖動地圖或按方向鈕微調。
///
/// 地圖一開始停在 [initialCenter]，那不算選定；拖動、按方向鈕或由外面給 [value]
/// 才算。拖動不是唯一的方法，讀屏使用者用方向鈕。
class LocationPickerMap extends StatefulWidget {
  const LocationPickerMap({
    super.key,
    required this.initialCenter,
    required this.value,
    required this.onChanged,
    this.placeLabel,
    this.enabled = true,
    this.mapBuilder,
  });

  final TripMapPoint initialCenter;
  final TripMapPoint? value;
  final ValueChanged<TripMapPoint> onChanged;

  /// [value] 所在的地點名稱（從地址選到的）。
  final String? placeLabel;
  final bool enabled;
  final TripMapCanvasBuilder? mapBuilder;

  @override
  State<LocationPickerMap> createState() => _LocationPickerMapState();
}

class _LocationPickerMapState extends State<LocationPickerMap> {
  final _controller = TripMapController();
  late TripMapPoint _center = widget.value ?? widget.initialCenter;
  late double _zoom = widget.value == null ? _browseZoom : _placeZoom;

  /// 上次由畫面移動地圖之後，使用者有沒有碰過地圖。
  bool _touched = false;

  @override
  void didUpdateWidget(LocationPickerMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    final value = widget.value;
    if (value != null) {
      if (value != _center) _moveTo(value, math.max(_zoom, _placeZoom));
    } else if (widget.initialCenter != oldWidget.initialCenter) {
      _moveTo(widget.initialCenter, _browseZoom);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _moveTo(TripMapPoint point, double zoom) {
    _touched = false;
    _center = point;
    _zoom = zoom;
    _controller.move(point, zoom);
  }

  void _handleIdle(TripMapCameraPosition position) {
    if (!mounted) return;
    if (_zoom != position.zoom) setState(() => _zoom = position.zoom);
    if (!_touched || !widget.enabled) return;
    if (mapPointDistance(_center, position.target) < 0.5) return;
    _center = position.target;
    widget.onChanged(position.target);
  }

  double get _nudgeMeters {
    final metersPerPoint =
        156543.03392 * _longitudeScale(_center.latitude) / math.pow(2, _zoom);
    final raw = metersPerPoint * _nudgePoints;
    const steps = [5, 10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000];
    return steps.lastWhere((step) => step <= raw, orElse: () => 5).toDouble();
  }

  void _nudge(double north, double east) {
    final meters = _nudgeMeters;
    final point = TripMapPoint(
      (_center.latitude + north * meters / _metersPerDegree).clamp(-85.0, 85.0),
      _center.longitude +
          east *
              meters /
              (_metersPerDegree * _longitudeScale(_center.latitude)),
    );
    _moveTo(point, _zoom);
    widget.onChanged(point);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final value = widget.value;
    final place = widget.placeLabel;
    final status = value == null
        ? '還沒選位置。拖動地圖，讓圖釘對準要去的地方。'
        : '已選定：${place == null ? '' : '$place\n'}${mapPointLabel(value)}';
    final meters = _nudgeMeters;
    final distance = meters >= 1000
        ? '${(meters / 1000).round()} 公里'
        : '${meters.round()} 公尺';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: appIsRegularSizeClass(context) ? 240 : 190,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(TpRadius.grouped),
            child: Semantics(
              container: true,
              image: true,
              label: '選位置的地圖，圖釘在正中央。可以用下方的方向按鈕移動。',
              child: ExcludeSemantics(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    IgnorePointer(
                      ignoring: !widget.enabled,
                      child: Listener(
                        onPointerDown: (_) => _touched = true,
                        child: buildTripMapCanvas(
                          TripMapCanvasConfig(
                            controller: _controller,
                            tilePreset: kTripMapTilePresets.first,
                            initialFitPoints: const [],
                            initialCenter: _center,
                            initialZoom: _zoom,
                            initialPadding: EdgeInsets.zero,
                            onCameraIdle: _handleIdle,
                            claimsGestures: true,
                            mapKey: const ValueKey('location-picker-canvas'),
                          ),
                          builder: widget.mapBuilder,
                        ),
                      ),
                    ),
                    const IgnorePointer(child: Center(child: _Pin())),
                  ],
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            TpSpacing.s4,
            TpSpacing.s2,
            TpSpacing.s4,
            TpSpacing.s2,
          ),
          child: Semantics(
            liveRegion: true,
            container: true,
            child: Text(
              status,
              key: const ValueKey('location-picker-status'),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: TpSpacing.s2,
          runSpacing: TpSpacing.s1,
          children: [
            for (final (label, key, north, east) in const [
              ('往北', 'north', 1.0, 0.0),
              ('往南', 'south', -1.0, 0.0),
              ('往西', 'west', 0.0, -1.0),
              ('往東', 'east', 0.0, 1.0),
            ])
              MergeSemantics(
                child: Semantics(
                  hint: '圖釘移動 $distance',
                  child: TpButton(
                    key: ValueKey('location-picker-$key'),
                    label: label,
                    size: TpButtonSize.inline,
                    role: TpButtonRole.secondary,
                    onPressed: widget.enabled
                        ? () => _nudge(north, east)
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

/// 尖端落在正中央的圖釘；外圈用卡片色，在固定淺色的圖磚上兩種外觀都看得清楚。
class _Pin extends StatelessWidget {
  const _Pin();

  static const _size = Size(32, 40);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Transform.translate(
      offset: Offset(0, -_size.height / 2),
      child: CustomPaint(
        key: const ValueKey('location-picker-pin'),
        size: _size,
        painter: _PinPainter(
          fill: scheme.tintFill,
          outline: scheme.surfaceContainerLow,
        ),
      ),
    );
  }
}

class _PinPainter extends CustomPainter {
  const _PinPainter({required this.fill, required this.outline});

  final Color fill;
  final Color outline;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2 - 2;
    final center = Offset(size.width / 2, size.width / 2);
    final body = Path()
      ..moveTo(center.dx, size.height)
      ..cubicTo(
        center.dx - 4,
        size.height - 8,
        center.dx - radius,
        center.dy + 12,
        center.dx - radius,
        center.dy,
      )
      ..arcToPoint(
        Offset(center.dx + radius, center.dy),
        radius: Radius.circular(radius),
      )
      ..cubicTo(
        center.dx + radius,
        center.dy + 12,
        center.dx + 4,
        size.height - 8,
        center.dx,
        size.height,
      )
      ..close();
    canvas
      ..drawPath(body, Paint()..color = fill)
      ..drawPath(
        body,
        Paint()
          ..color = outline
          ..style = PaintingStyle.stroke
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = 2,
      )
      ..drawCircle(center, 5, Paint()..color = outline);
  }

  @override
  bool shouldRepaint(_PinPainter oldDelegate) =>
      fill != oldDelegate.fill || outline != oldDelegate.outline;
}

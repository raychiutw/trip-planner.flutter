import 'package:flutter/material.dart';

import '../../../api/places_autocomplete_session.dart';
import '../../../api/poi_repository.dart';
import '../../../app/error_message.dart';
import '../../../models/place_prediction.dart';
import '../../../models/poi_type.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_activity_indicator.dart';
import '../../../ui/tp_compact_time_field.dart';
import '../../../ui/tp_form.dart';
import '../../../ui/tp_picker_field.dart';
import '../../map/location_picker_map.dart';
import '../../map/map_adapter.dart';
import 'entry_edit_sheet.dart' show entryTimeRangeValid;

const _defaultPoiType = 'attraction';

/// 選到地址後微調多遠以內，還用那個地址稱呼這個位置。
const _nearbyMeters = 300.0;

/// 自訂停留點的草稿：欄位、地址查詢與選定的位置。
///
/// 由新增停留點畫面持有，切到搜尋或收藏再回來時內容還在。
class CustomStopController extends ChangeNotifier {
  CustomStopController({required PoiRepository Function() repository})
    : _repository = repository {
    name.addListener(notifyListeners);
    note.addListener(notifyListeners);
  }

  final PoiRepository Function() _repository;
  late final _session = PlacesAutocompleteSession(repository: _repository());

  final name = TextEditingController();
  final address = TextEditingController();
  final note = TextEditingController();
  final timeGroup = TpTimeFieldGroup();

  String _poiType = _defaultPoiType;
  TimeOfDay? _start;
  TimeOfDay? _end;
  TripMapPoint? _position;
  ({String name, TripMapPoint point})? _place;
  List<PlacePrediction> _candidates = const [];
  bool _lookingUp = false;
  String? _lookupMessage;
  int _request = 0;
  bool _disposed = false;

  String get poiType => _poiType;
  set poiType(String value) {
    _poiType = value;
    notifyListeners();
  }

  TimeOfDay? get start => _start;
  set start(TimeOfDay? value) {
    _start = value;
    notifyListeners();
  }

  TimeOfDay? get end => _end;
  set end(TimeOfDay? value) {
    _end = value;
    notifyListeners();
  }

  /// 選定的位置；拖過地圖、按過方向鈕或選過地址才有。
  TripMapPoint? get position => _position;
  set position(TripMapPoint? value) {
    _position = value;
    notifyListeners();
  }

  /// 位置還在選到的地址附近時的稱呼。
  String? get placeLabel {
    final place = _place;
    final position = _position;
    if (place == null || position == null) return null;
    final meters = mapPointDistance(place.point, position);
    if (meters < 1) return place.name;
    return meters <= _nearbyMeters ? '${place.name}附近' : null;
  }

  List<PlacePrediction> get candidates => _candidates;
  bool get lookingUp => _lookingUp;

  /// 查不到地址的原因與接下來可以怎麼做。
  String? get lookupMessage => _lookupMessage;

  bool get timeValid => entryTimeRangeValid(_start, _end);

  bool get canSubmit =>
      name.text.trim().isNotEmpty && _position != null && timeValid;

  /// 填了一部分但還不能加入時，說明還差什麼。
  String? get incompleteReason {
    if (!isDirty || canSubmit) return null;
    final missing = [
      if (name.text.trim().isEmpty) '地點名稱',
      if (_position == null) '位置',
    ];
    return [
      if (missing.isNotEmpty) '缺${missing.join('、')}',
      if (!timeValid) '結束時間需晚於開始時間',
    ].join('；');
  }

  bool get isDirty =>
      name.text.trim().isNotEmpty ||
      address.text.trim().isNotEmpty ||
      note.text.trim().isNotEmpty ||
      _poiType != _defaultPoiType ||
      _start != null ||
      _end != null ||
      _position != null;

  void clear() {
    _place = null;
    _position = null;
    _start = null;
    _end = null;
    _poiType = _defaultPoiType;
    name.clear();
    address.clear();
    note.clear();
    addressChanged();
  }

  /// 地址改了：收起舊候選並讓還沒回來的查詢作廢。
  void addressChanged() {
    _request++;
    _candidates = const [];
    _lookingUp = false;
    _lookupMessage = null;
    notifyListeners();
  }

  /// 按鍵盤的「搜尋」才查；每次查詢都計費。
  Future<void> lookUpAddress() async {
    final query = address.text.trim();
    if (query.isEmpty || _lookingUp || _candidates.isNotEmpty) return;
    if (query.length < 2) {
      _lookupMessage = '地址至少要輸入 2 個字。';
      notifyListeners();
      return;
    }
    await _run(() async {
      final found = await _session.autocomplete(query);
      return () {
        _candidates = found;
        if (found.isEmpty) {
          _lookupMessage = '找不到「$query」。換個寫法再查，或直接拖動地圖定位。';
        }
      };
    }, fallback: '現在查不到地址。請確認網路後再查一次，或直接拖動地圖定位。');
  }

  Future<void> pick(PlacePrediction candidate) async {
    if (_lookingUp) return;
    const unresolved = '這個地址沒有可用的位置。請改選其他候選，或直接拖動地圖定位。';
    await _run(() async {
      final details = await _session.resolve(candidate.placeId);
      final lat = details.lat;
      final lng = details.lng;
      return () {
        if (lat == null || lng == null || lat.abs() > 90 || lng.abs() > 180) {
          _lookupMessage = unresolved;
          return;
        }
        final point = TripMapPoint(lat, lng);
        _place = (name: candidate.primaryText, point: point);
        _position = point;
        _candidates = const [];
        address.text = candidate.primaryText;
      };
    }, fallback: unresolved);
  }

  Future<void> _run(
    Future<VoidCallback> Function() work, {
    required String fallback,
  }) async {
    final request = ++_request;
    _lookingUp = true;
    _lookupMessage = null;
    notifyListeners();
    VoidCallback apply;
    try {
      apply = await work();
    } on Exception catch (error) {
      final quota = mapsQuotaMessage(error);
      apply = () => _lookupMessage = quota == null
          ? fallback
          : '${quota.replaceFirst(RegExp(r'。$'), '')}。仍可直接拖動地圖定位。';
    }
    if (_disposed || request != _request) return;
    _lookingUp = false;
    apply();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    name.dispose();
    address.dispose();
    note.dispose();
    timeGroup.dispose();
    super.dispose();
  }
}

/// 自訂停留點的欄位：名稱、分類、地址、地圖、時間與備註。
class CustomStopForm extends StatelessWidget {
  const CustomStopForm({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.enabled = true,
    this.placeOnly = false,
    this.mapBuilder,
  });

  final CustomStopController controller;

  /// 還沒選位置時地圖停在哪裡。
  final TripMapPoint initialCenter;
  final bool enabled;
  final bool placeOnly;
  final TripMapCanvasBuilder? mapBuilder;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TpFormSection(
          footer: '輸入地址後按鍵盤的「搜尋」，選一個候選，地圖就會移過去。地址只用來找位置，不會存進行程。',
          children: [
            TpFormTextField(
              fieldKey: const ValueKey('custom-stop-name'),
              controller: controller.name,
              label: '地點名稱',
              enabled: enabled,
              textInputAction: TextInputAction.next,
            ),
            TpPickerField<String>(
              key: const ValueKey('custom-stop-type'),
              label: '分類',
              grouped: true,
              value: controller.poiType,
              options: kPoiTypeLabels,
              onChanged: enabled ? (value) => controller.poiType = value : null,
            ),
            TpFormTextField(
              fieldKey: const ValueKey('custom-stop-address'),
              controller: controller.address,
              label: '地址',
              enabled: enabled,
              textInputAction: TextInputAction.search,
              onChanged: (_) => controller.addressChanged(),
              onSubmitted: (_) => controller.lookUpAddress(),
            ),
          ],
        ),
        if (controller.lookingUp)
          Padding(
            padding: const EdgeInsets.only(bottom: TpSpacing.s4),
            child: Semantics(
              container: true,
              liveRegion: true,
              label: '查詢地址中',
              child: Center(
                child: TpActivityIndicator(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (controller.lookupMessage case final message?)
          Semantics(
            key: const ValueKey('custom-stop-address-message'),
            liveRegion: true,
            container: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                TpSpacing.s4,
                0,
                TpSpacing.s4,
                TpSpacing.s4,
              ),
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ),
        if (controller.candidates.isNotEmpty)
          Semantics(
            container: true,
            explicitChildNodes: true,
            liveRegion: true,
            label: '找到 ${controller.candidates.length} 個候選',
            child: TpFormSection(
              title: '選擇地址',
              children: [
                for (final candidate in controller.candidates)
                  TpFormRow(
                    key: ValueKey('custom-stop-place-${candidate.placeId}'),
                    label: candidate.primaryText,
                    subtitle: candidate.secondaryText.isEmpty
                        ? null
                        : candidate.secondaryText,
                    trailing: const SizedBox.shrink(),
                    onTap: enabled && !controller.lookingUp
                        ? () => controller.pick(candidate)
                        : null,
                  ),
              ],
            ),
          ),
        LocationPickerMap(
          initialCenter: initialCenter,
          value: controller.position,
          placeLabel: controller.placeLabel,
          enabled: enabled,
          mapBuilder: mapBuilder,
          onChanged: (point) => controller.position = point,
        ),
        const SizedBox(height: TpSpacing.s5),
        if (!placeOnly) ...[
          TpFormSection(
            title: '時間（選填）',
            children: [
              _time(
                label: '開始',
                name: 'start',
                value: controller.start,
                onChanged: (value) => controller.start = value,
              ),
              _time(
                label: '結束',
                name: 'end',
                value: controller.end,
                fallback: controller.start,
                errorText: controller.timeValid ? null : '結束時間需晚於開始時間',
                onChanged: (value) => controller.end = value,
              ),
            ],
          ),
          TpFormSection(
            children: [
              TpFormTextField(
                fieldKey: const ValueKey('custom-stop-note'),
                controller: controller.note,
                label: '備註',
                hint: '備註（選填）',
                enabled: enabled,
                minLines: 3,
                maxLines: 8,
                keyboardType: TextInputType.multiline,
                textInputAction: TextInputAction.newline,
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _time({
    required String label,
    required String name,
    required TimeOfDay? value,
    required ValueChanged<TimeOfDay?> onChanged,
    TimeOfDay? fallback,
    String? errorText,
  }) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: TpSpacing.s4,
      vertical: TpSpacing.s1,
    ),
    child: TpCompactTimeField(
      label: label,
      buttonKey: ValueKey('custom-stop-$name'),
      clearKey: ValueKey('custom-stop-$name-clear'),
      errorKey: ValueKey('custom-stop-$name-error'),
      value: value,
      group: controller.timeGroup,
      enabled: enabled,
      fallbackValue: fallback ?? const TimeOfDay(hour: 9, minute: 0),
      errorText: errorText,
      onChanged: onChanged,
      onCleared: () => onChanged(null),
    ),
  );
}

/// 「目的地」一步(建立/編輯共用):POI 搜尋 + 最近搜尋 + 常用地區 + 已選清單(拖曳/移除)。
/// 自管搜尋狀態;透過 callback 回報加入/移除/排序。
library;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/adaptive.dart';
import '../../../app/app_form_page.dart';
import '../../../app/error_message.dart';
import '../../../models/destination_input.dart';
import '../../../models/poi_search_result.dart';
import '../../../models/trip_countries.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_activity_indicator.dart';
import '../../../ui/tp_form.dart';
import '../../favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;

const _hotDestinations = [
  DestinationInput(name: '沖繩', country: 'JP'),
  DestinationInput(name: '東京', country: 'JP'),
  DestinationInput(name: '京都', country: 'JP'),
  DestinationInput(name: '首爾', country: 'KR'),
  DestinationInput(name: '曼谷', country: 'TH'),
  DestinationInput(name: '台北', country: 'TW'),
];
const _maxRecentDestinations = 6;

class RecentDestinations extends Notifier<List<DestinationInput>> {
  @override
  List<DestinationInput> build() => const [];

  void push(DestinationInput destination) {
    final name = destination.name.trim();
    if (name.isEmpty) return;
    state = [
      destination,
      for (final item in state)
        if (item.name.trim() != name) item,
    ].take(_maxRecentDestinations).toList(growable: false);
  }
}

/// 這次填表期間搜尋過的目的地；表單畫面要 watch，離開這一步才不會消失。
final recentDestinationsProvider =
    NotifierProvider.autoDispose<RecentDestinations, List<DestinationInput>>(
      RecentDestinations.new,
    );

class DestinationPicker extends ConsumerStatefulWidget {
  const DestinationPicker({
    super.key,
    this.enabled = true,
    required this.destinations,
    required this.onAdd,
    required this.onRemove,
    required this.onReorder,
    this.error,
    this.onRetry,
  });

  final bool enabled;
  final List<DestinationInput> destinations;
  final void Function(DestinationInput) onAdd;
  final void Function(int) onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;

  /// 自動儲存失敗的說明與重試。
  final String? error;
  final VoidCallback? onRetry;

  @override
  ConsumerState<DestinationPicker> createState() => _DestinationPickerState();
}

class _DestinationPickerState extends ConsumerState<DestinationPicker> {
  final _search = TextEditingController();
  List<PoiSearchResult> _results = const [];
  bool _searching = false;
  int _searchRequest = 0;

  /// 搜尋回饋:null 表示沒有要提示的狀態。
  String? _searchStatus;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    if (!widget.enabled) return;
    final q = _search.text.trim();
    if (q.length < 2) return;
    final request = ++_searchRequest;
    setState(() {
      _searching = true;
      _searchStatus = null;
    });
    try {
      final r = await ref
          .read(poiRepositoryProvider)
          .searchPois(q: q, region: '全部地區');
      if (mounted && request == _searchRequest) {
        setState(() {
          _results = r;
          _searchStatus = r.isEmpty ? '找不到符合的地點' : null;
        });
      }
    } on Exception catch (error) {
      if (mounted && request == _searchRequest) {
        setState(() {
          _results = const [];
          _searchStatus = mapsQuotaMessage(error) ?? '搜尋失敗，請稍後再試';
        });
      }
    } finally {
      if (mounted && request == _searchRequest) {
        setState(() => _searching = false);
      }
    }
  }

  void _reset() {
    _searchRequest++;
    setState(() {
      _results = const [];
      _searching = false;
      _searchStatus = null;
    });
  }

  bool _isSelected(DestinationInput d) =>
      widget.destinations.any((item) => item.name == d.name);

  void _toggle(DestinationInput d) {
    final index = widget.destinations.indexWhere((item) => item.name == d.name);
    index < 0 ? widget.onAdd(d) : widget.onRemove(index);
  }

  void _pick(PoiSearchResult p) {
    final destination = DestinationInput.fromPoi(p);
    _toggle(destination);
    ref.read(recentDestinationsProvider.notifier).push(destination);
  }

  Widget _checkRow(
    DestinationInput d, {
    Key? key,
    String? subtitle,
    VoidCallback? onTap,
  }) => TpFormCheckRow(
    key: key,
    label: d.name,
    subtitle: subtitle ?? _countryLabel(d),
    checked: _isSelected(d),
    onChanged: widget.enabled ? (_) => (onTap ?? () => _toggle(d))() : null,
  );

  String? _countryLabel(DestinationInput d) =>
      d.country == null ? null : countryName(d.country!);

  @override
  Widget build(BuildContext context) {
    final dests = widget.destinations;
    final recent = ref.watch(recentDestinationsProvider);
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return AppFormPage.step(
      title: '目的地',
      error: widget.error,
      onRetry: widget.onRetry,
      children: [
        AppSearchField(
          fieldKey: const ValueKey('dest-poi-search'),
          enabled: widget.enabled,
          controller: _search,
          // 大字級下單行放不下完整提示，縮短提示而不是截斷。
          placeholder: isLargeTextScale(context) ? '搜尋地點' : '搜尋城市或景點',
          onChanged: (value) {
            if (value.isEmpty) _reset();
          },
          onSubmitted: (_) => _run(),
        ),
        const SizedBox(height: TpSpacing.s4),
        if (_searching)
          Padding(
            padding: const EdgeInsets.only(bottom: TpSpacing.s4),
            child: Semantics(
              liveRegion: true,
              label: '搜尋中',
              child: Center(child: TpActivityIndicator(color: muted)),
            ),
          ),
        if (_searchStatus case final status?)
          Semantics(
            key: const ValueKey('dest-search-status'),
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
                status,
                style: Theme.of(
                  context,
                ).textTheme.bodyMedium?.copyWith(color: muted),
              ),
            ),
          ),
        if (_results.isNotEmpty)
          TpFormSection(
            title: '搜尋結果',
            children: [
              for (final r in _results.take(8))
                _checkRow(
                  DestinationInput.fromPoi(r),
                  key: ValueKey('poi-result-${r.placeId}'),
                  subtitle: r.address,
                  onTap: () => _pick(r),
                ),
            ],
          ),
        if (dests.isNotEmpty)
          TpFormSection(
            title: '已選',
            footer: dests.length > 1 ? '長按並拖曳可以調整順序。' : null,
            children: [
              IgnorePointer(
                ignoring: !widget.enabled,
                child: ReorderableListView(
                  padding: EdgeInsets.zero,
                  buildDefaultDragHandles: widget.enabled,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  onReorderItem: widget.onReorder,
                  children: [
                    for (var i = 0; i < dests.length; i++)
                      MetaData(
                        key: ValueKey('dest-$i-${dests[i].name}'),
                        behavior: HitTestBehavior.opaque,
                        child: TpFormRow(
                          leading: Icon(
                            CupertinoIcons.location_solid,
                            color: muted,
                          ),
                          label: dests[i].name,
                          trailing: IconButton(
                            tooltip: '移除${dests[i].name}',
                            icon: const Icon(CupertinoIcons.xmark, size: 18),
                            onPressed: widget.enabled
                                ? () => widget.onRemove(i)
                                : null,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        if (recent.isNotEmpty)
          TpFormSection(
            key: const ValueKey('dest-recent-dests'),
            title: '最近搜尋',
            children: [
              for (final d in recent)
                _checkRow(d, key: ValueKey('dest-recent-${d.name}')),
            ],
          ),
        TpFormSection(
          title: '常用地區',
          children: [
            for (final d in _hotDestinations)
              _checkRow(d, key: ValueKey('dest-hot-${d.name}')),
          ],
        ),
      ],
    );
  }
}

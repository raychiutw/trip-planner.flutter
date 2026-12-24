/// 目的地編輯器(建立/編輯共用):POI 搜尋 + 熱門 chips + 已選清單(拖曳/移除)。
/// 自管搜尋狀態;透過 callback 回報加入/移除/排序。
library;

import 'package:flutter/material.dart';
import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/adaptive.dart';
import '../../../app/error_message.dart';
import '../../../models/destination_input.dart';
import '../../../models/poi_search_result.dart';
import '../../../theme/tokens.dart';
import '../../../ui/dynamic_type.dart';
import '../../../ui/tp_chip.dart';
import '../../favorites/explore/explore_controller.dart'
    show poiRepositoryProvider;

const _hotDestinations = [
  ('沖繩', 'JP'),
  ('東京', 'JP'),
  ('京都', 'JP'),
  ('首爾', 'KR'),
  ('曼谷', 'TH'),
  ('台北', 'TW'),
];
const _maxRecentDestinations = 6;

class DestinationPicker extends ConsumerStatefulWidget {
  const DestinationPicker({
    super.key,
    this.enabled = true,
    required this.destinations,
    required this.onAdd,
    required this.onRemove,
    required this.onReorder,
  });

  final bool enabled;
  final List<DestinationInput> destinations;
  final void Function(DestinationInput) onAdd;
  final void Function(int) onRemove;
  final void Function(int oldIndex, int newIndex) onReorder;

  @override
  ConsumerState<DestinationPicker> createState() => _DestinationPickerState();
}

class _DestinationPickerState extends ConsumerState<DestinationPicker> {
  final _search = TextEditingController();
  List<PoiSearchResult> _results = const [];
  List<DestinationInput> _recentDestinations = const [];
  bool _searching = false;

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
    setState(() {
      _searching = true;
      _searchStatus = null;
    });
    try {
      final r = await ref
          .read(poiRepositoryProvider)
          .searchPois(q: q, region: '全部地區');
      if (mounted) {
        setState(() {
          _results = r;
          _searchStatus = r.isEmpty ? '找不到符合的地點' : null;
        });
      }
    } on Exception catch (error) {
      if (mounted) {
        setState(() {
          _results = const [];
          _searchStatus = mapsQuotaMessage(error) ?? '搜尋失敗，請稍後再試';
        });
      }
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  void _pick(PoiSearchResult p) {
    if (!widget.enabled) return;
    final destination = DestinationInput.fromPoi(p);
    widget.onAdd(destination);
    _search.clear();
    setState(() {
      _results = const [];
      _searchStatus = null;
      _recentDestinations = _pushRecentDestination(
        _recentDestinations,
        destination,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final dests = widget.destinations;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: AppSearchField(
                fieldKey: const ValueKey('dest-poi-search'),
                enabled: widget.enabled,
                controller: _search,
                // 大字級下單行放不下括號補充，縮短提示而不是截斷。
                placeholder: isLargeTextScale(context) ? '搜尋地點' : '搜尋地點（城市、景點）',
                onSubmitted: (_) => _run(),
              ),
            ),
            const SizedBox(width: TpSpacing.s2),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.tintFill,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
              ),
              key: const ValueKey('dest-poi-search-btn'),
              tooltip: '搜尋地點',
              onPressed: widget.enabled ? _run : null,
              icon: _searching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator.adaptive(strokeWidth: 2),
                    )
                  : const Icon(CupertinoIcons.search),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: TpSpacing.s2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: TpSpacing.s2,
                runSpacing: TpSpacing.s2,
                children: [
                  for (final (name, country) in _hotDestinations)
                    TpChip(
                      label: name,
                      onPressed: widget.enabled
                          ? () => widget.onAdd(
                              DestinationInput(name: name, country: country),
                            )
                          : null,
                    ),
                ],
              ),
              if (_recentDestinations.isNotEmpty) ...[
                const SizedBox(height: TpSpacing.s2),
                Text(
                  '最近搜尋',
                  key: const ValueKey('dest-recent-dests'),
                  style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: TpSpacing.s1),
                Wrap(
                  spacing: TpSpacing.s2,
                  runSpacing: TpSpacing.s2,
                  children: [
                    for (final destination in _recentDestinations)
                      TpChip(
                        key: ValueKey('dest-recent-${destination.name}'),
                        label: destination.name,
                        onPressed: widget.enabled
                            ? () => widget.onAdd(destination)
                            : null,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        if (_searchStatus case final status?)
          Semantics(
            key: const ValueKey('dest-search-status'),
            liveRegion: true,
            container: true,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TpSpacing.s2),
              child: Text(
                status,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ),
        if (_results.isNotEmpty)
          ..._results
              .take(8)
              .map(
                (r) => ListTile(
                  dense: true,
                  key: ValueKey('poi-result-${r.placeId}'),
                  title: Text(r.name),
                  subtitle: r.address == null ? null : Text(r.address!),
                  trailing: const Icon(CupertinoIcons.add),
                  onTap: widget.enabled ? () => _pick(r) : null,
                ),
              ),
        if (dests.isNotEmpty)
          IgnorePointer(
            ignoring: !widget.enabled,
            child: ReorderableListView(
              buildDefaultDragHandles: widget.enabled,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              onReorderItem: widget.onReorder, // newIndex 已調整
              children: [
                for (var i = 0; i < dests.length; i++)
                  ListTile(
                    key: ValueKey('dest-$i-${dests[i].name}'),
                    leading: const Icon(CupertinoIcons.location_solid),
                    title: Text(dests[i].name),
                    trailing: IconButton(
                      tooltip: '移除${dests[i].name}',
                      icon: const Icon(CupertinoIcons.xmark),
                      onPressed: widget.enabled
                          ? () => widget.onRemove(i)
                          : null,
                    ),
                  ),
              ],
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.symmetric(vertical: TpSpacing.s2),
            child: Text(
              '至少選 1 個目的地',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

List<DestinationInput> _pushRecentDestination(
  List<DestinationInput> current,
  DestinationInput destination,
) {
  final name = destination.name.trim();
  if (name.isEmpty) return current;
  return [
    destination,
    for (final item in current)
      if (item.name.trim() != name) item,
  ].take(_maxRecentDestinations).toList(growable: false);
}

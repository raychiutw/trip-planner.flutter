import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/adaptive.dart';
import '../../models/display_format.dart';
import '../../models/trip.dart';
import '../../theme/tokens.dart';
import '../../ui/tp_form.dart';
import '../../ui/tp_tap_target.dart';
import '../../theme/button_styles.dart';
import 'trip_card.dart';
import 'trip_search.dart';

/// 下拉箭頭相對標題的不透明度 —— 次要提示，比標題淡一階。
const double _chevronOpacity = 0.6;

/// AppBar 內的目前行程標題；點擊後以 HIG sheet 切換行程。
class TripTitleButton extends StatelessWidget {
  const TripTitleButton({
    super.key,
    required this.currentTripId,
    required this.currentTitle,
    required this.trips,
    required this.onSelected,
  });

  final String currentTripId;
  final String currentTitle;
  final List<TripSummary> trips;
  final ValueChanged<String> onSelected;

  Future<void> _openPicker(BuildContext context) => _pickTrip(
    context,
    currentTripId: currentTripId,
    trips: trips,
    onSelected: onSelected,
  );

  @override
  Widget build(BuildContext context) {
    final hasTrips = trips.isNotEmpty;
    final canSelect = trips.length > 1;
    // 跟著所在 bar 的前景色，媒體背景上才不會變成讀不到的暗色。
    final foreground = IconTheme.of(context).color;
    return Semantics(
      key: const ValueKey('trip-title-button'),
      container: true,
      button: true,
      enabled: canSelect,
      label: '目前行程',
      value: currentTitle,
      hint: canSelect
          ? '點兩下切換行程'
          : hasTrips
          ? '只有一個行程'
          : null,
      onTap: canSelect ? () => _openPicker(context) : null,
      excludeSemantics: true,
      child: TextButton(
        onPressed: canSelect ? () => _openPicker(context) : null,
        style:
            tpButtonStyle(
              Theme.of(context),
              size: TpButtonSize.capsule,
              role: TpButtonRole.plain,
            ).copyWith(
              padding: const WidgetStatePropertyAll(EdgeInsets.zero),
              alignment: Alignment.centerLeft,
              foregroundColor: WidgetStatePropertyAll(foreground),
            ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                currentTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                // theme 的 titleLarge 自帶 onSurface，會蓋掉 bar 前景；明確
                // 改回 bar 前景，單一行程停用切換時文字也不跟著按鈕變淡。
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: foreground,
                ),
              ),
            ),
            if (canSelect) ...[
              const SizedBox(width: TpSpacing.s1),
              // 箭頭是次要提示，比標題淡一階，讓標題看得出可點；沿用 bar 的
              // 前景色再降階，媒體背景與一般背景都成立。
              Icon(
                CupertinoIcons.chevron_down,
                size: 14,
                color: foreground?.withValues(alpha: _chevronOpacity),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

Future<void> _pickTrip(
  BuildContext context, {
  required String currentTripId,
  required List<TripSummary> trips,
  required ValueChanged<String> onSelected,
}) async {
  final selected = await showAppSelectionSheet<String>(
    context,
    title: '切換行程',
    builder: (sheetContext, select) => _TripPickerSheet(
      currentTripId: currentTripId,
      trips: trips,
      onSelected: select,
    ),
  );
  if (selected != null && selected != currentTripId) onSelected(selected);
}

class TripSwitchButton extends StatelessWidget {
  const TripSwitchButton({
    super.key,
    required this.currentTripId,
    required this.currentTitle,
    required this.trips,
    required this.onSelected,
  });

  final String currentTripId;
  final String currentTitle;
  final List<TripSummary> trips;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    void open() => _pickTrip(
      context,
      currentTripId: currentTripId,
      trips: trips,
      onSelected: onSelected,
    );
    return Semantics(
      container: true,
      button: true,
      label: '目前行程',
      value: currentTitle,
      hint: '點兩下切換行程',
      onTap: open,
      excludeSemantics: true,
      child: TpTapTarget(
        onTap: open,
        child: SizedBox.square(
          dimension: TpSpacing.tapMin,
          child: Icon(
            CupertinoIcons.chevron_down,
            size: 20,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _TripPickerSheet extends StatefulWidget {
  const _TripPickerSheet({
    required this.currentTripId,
    required this.trips,
    required this.onSelected,
  });

  final String currentTripId;
  final List<TripSummary> trips;
  final ValueChanged<String> onSelected;

  @override
  State<_TripPickerSheet> createState() => _TripPickerSheetState();
}

class _TripPickerSheetState extends State<_TripPickerSheet> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// 目前的行程在最前，其餘依最後編輯的時間。
  List<TripSummary> get _recent => [...widget.trips]
    ..sort((a, b) {
      final current = widget.currentTripId;
      if (a.tripId == current || b.tripId == current) {
        return a.tripId == b.tripId
            ? 0
            : a.tripId == current
            ? -1
            : 1;
      }
      return (b.updatedAt ?? '').compareTo(a.updatedAt ?? '');
    });

  @override
  Widget build(BuildContext context) {
    final trips = searchTrips(_recent, _query);
    return Column(
      key: const ValueKey('trip-picker-sheet'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: TpSpacing.s4),
          child: AppSearchField(
            fieldKey: const ValueKey('trip-picker-search'),
            controller: _searchController,
            placeholder: '搜尋行程',
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Expanded(
          child: trips.isEmpty
              ? Center(
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      '找不到行程',
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(TpSpacing.s4),
                  child: TpFormSection(
                    title: _query.trim().isEmpty ? '最近的行程' : '搜尋結果',
                    children: [
                      for (final trip in trips)
                        TpFormChoiceRow(
                          key: ValueKey('trip-picker-item-${trip.tripId}'),
                          leading: const _TripBadge(),
                          label: trip.displayTitle,
                          subtitle: _subtitle(trip),
                          selected: trip.tripId == widget.currentTripId,
                          onSelected: () => widget.onSelected(trip.tripId),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  static String? _subtitle(TripSummary trip) {
    final parts = [
      ?formatTripDateRange(trip.startDate, trip.endDate),
      if (trip.role case final role?) role == 'owner' ? '我的' : '共編',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

class _TripBadge extends StatelessWidget {
  const _TripBadge();

  @override
  Widget build(BuildContext context) {
    final tone = Theme.of(context).colorScheme.tone(TpTone.brown);
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: tone.container,
        borderRadius: BorderRadius.circular(TpRadius.md),
      ),
      child: Icon(CupertinoIcons.briefcase, size: 20, color: tone.foreground),
    );
  }
}

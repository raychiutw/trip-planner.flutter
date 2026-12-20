/// 行程表單的「國家」段（建立/編輯共用）：依目的地帶入，可從常去國家增刪。
library;

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';

import '../../../models/trip_countries.dart';
import '../../../theme/tokens.dart';
import '../../../ui/tp_chip.dart';
import '../../../ui/tp_settings_group.dart';

class TripCountrySection extends StatefulWidget {
  const TripCountrySection({
    super.key,
    required this.selected,
    required this.suggested,
    required this.hasDestinations,
    required this.onAdd,
    required this.onRemove,
    this.enabled = true,
  });

  final List<String> selected;
  final List<String> suggested;
  final bool hasDestinations;
  final ValueChanged<String> onAdd;
  final ValueChanged<String> onRemove;
  final bool enabled;

  @override
  State<TripCountrySection> createState() => _TripCountrySectionState();
}

const _collapsedCount = 8;

class _TripCountrySectionState extends State<TripCountrySection> {
  bool _picking = false;
  bool _showAll = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final empty = widget.selected.isEmpty;
    final showChips = _picking || (empty && widget.hasDestinations);
    final pickRow = TpSettingsRow(
      key: const ValueKey('trip-country-pick'),
      leading: Icon(
        CupertinoIcons.plus_circle_fill,
        color: theme.colorScheme.primary,
      ),
      title: '從常去國家挑',
      onTap: widget.enabled ? () => setState(() => _picking = !_picking) : null,
    );
    return Column(
      key: const ValueKey('trip-country-section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!empty)
          TpGroupedSurface(
            children: [
              for (final code in widget.selected)
                TpSettingsRow(
                  key: ValueKey('trip-country-row-$code'),
                  title: countryName(code),
                  subtitle: widget.suggested.contains(code) ? '依目的地帶入' : null,
                  trailing: IconButton(
                    tooltip: '移除國家：${countryName(code)}',
                    onPressed: widget.enabled
                        ? () => widget.onRemove(code)
                        : null,
                    icon: const Icon(CupertinoIcons.minus_circle_fill),
                    color: theme.colorScheme.error,
                  ),
                ),
              pickRow,
            ],
          )
        else ...[
          Semantics(
            liveRegion: true,
            child: Text(
              widget.hasDestinations
                  ? '抓不到目的地所在的國家。請從常去國家挑一個，用來建議旅行幣別。'
                  : '加入目的地後會帶入國家，也可以直接從常去國家挑。',
              key: const ValueKey('trip-country-hint'),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          if (!widget.hasDestinations) ...[
            const SizedBox(height: TpSpacing.s2),
            TpGroupedSurface(children: [pickRow]),
          ],
        ],
        if (showChips) ...[
          const SizedBox(height: TpSpacing.s2),
          Wrap(
            spacing: TpSpacing.s2,
            runSpacing: TpSpacing.s2,
            children: [
              for (final (index, (code, name)) in kTripCountries.indexed)
                if (_showAll ||
                    index < _collapsedCount ||
                    widget.selected.contains(code))
                  TpChip(
                    key: ValueKey('trip-country-chip-$code'),
                    label: name,
                    selected: widget.selected.contains(code),
                    onPressed: widget.enabled
                        ? () => widget.selected.contains(code)
                              ? widget.onRemove(code)
                              : widget.onAdd(code)
                        : null,
                  ),
              if (!_showAll)
                TpChip(
                  key: const ValueKey('trip-country-more'),
                  label: '更多國家',
                  selected: false,
                  onPressed: () => setState(() => _showAll = true),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

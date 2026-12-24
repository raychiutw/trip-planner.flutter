import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/widgets.dart';

import '../../ui/tp_action_item.dart';
import '../../ui/tp_glass_surface.dart';
import '../../ui/tp_more_menu.dart';
import 'map_adapter.dart';

class TripMapTypeButton extends StatelessWidget {
  const TripMapTypeButton({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final TripMapTilePreset selected;
  final ValueChanged<TripMapTilePreset> onSelected;

  @override
  Widget build(BuildContext context) {
    final label = '地圖樣式，目前為${selected.label}';
    return TpMoreMenuButton<TripMapTilePreset>(
      tooltip: '',
      items: [
        for (final preset in kTripMapTilePresets)
          TpActionItem(
            key: ValueKey('trip-map-type-${preset.style.name}'),
            value: preset,
            label: preset.label,
            selected: preset.style == selected.style,
          ),
      ],
      onSelected: onSelected,
      triggerBuilder: (context, onPressed) => TpNavigationGlassButton(
        role: TpNavigationGlassButtonRole.floatingControl,
        tooltip: label,
        onPressed: onPressed,
        child: const Icon(CupertinoIcons.layers_alt),
      ),
    );
  }
}
